namespace App;

use namespace HH\Lib\{C, Regex, SecureRandom, Str};
use type Illuminate\Queue\{Worker, WorkerOptions};
use namespace Hacklar;

function awsClient(
    string $endpoint,
    string $region,
    string $service,
    int $timeout,
): Hacklar\CurlClient {
    return new Hacklar\CurlClient(
        awsCredentials($endpoint, $region, $service),
        $timeout,
    );
}

function awsCredentials(
    string $endpoint,
    string $region,
    string $service,
): Hacklar\AwsSigning {
    return shape(
        'origin' => $endpoint,
        'region' => $region,
        'service' => $service,
        'credentials' => Hacklar\AwsCredentialChain::configured(),
    );
}

function awsRegion(): string {
    return Hacklar\AwsCredentialChain::region(\Illuminate\Support\Env::get<>);
}

function maintenance(): Hacklar\Maintenance {
    return new Hacklar\Maintenance(setting('MAINTENANCE_DIRECTORY', __DIR__));
}

function reverbCommands(
    \Illuminate\Console\Application $console,
    dict<string, string> $settings,
): void {
    $console->options(
        'reverb:start [--host=HOST] [--port=PORT] [--path=PATH] [--debug]',
        0,
        0,
        dict[
            'host' => Hacklar\OptionType::VALUE,
            'port' => Hacklar\OptionType::VALUE,
            'path' => Hacklar\OptionType::VALUE,
            'debug' => Hacklar\OptionType::FLAG,
        ],
        async $input ==> {
            $arguments = vec['node', __DIR__.'/../bin/reverb.mjs'];
            foreach (vec['host', 'port', 'path'] as $option) {
                $value = $input->option($option);
                if ($value is nonnull) $arguments[] = '--'.$option.'='.$value;
            }
            if ($input->flag('debug')) $arguments[] = '--debug';
            $environment = $settings;
            $inherited = \HH\global_get('_ENV') as dict<_, _>;
            foreach ($inherited as $name => $value) {
                if ($name is string && $value is string)
                    $environment[$name] = $value;
            }
            \pcntl_exec('/usr/bin/env', $arguments, $environment);
            throw new Hacklar\CommandFailed(
                'Could not start the local Reverb server',
            );
        },
    );
}

function announcementMembersJson(string $encoded): vec<mixed> {
    $error = null;
    $decoded = \json_decode_with_error(
        $encoded,
        inout $error,
        true,
        64,
        \JSON_FB_HACK_ARRAYS,
    );
    if ($error is nonnull || !($decoded is vec<_>))
        throw
            new Hacklar\CommandUsageError('Expected a JSON list in --members');
    return $decoded;
}

// The announce commands --members describes, each with an optional queue
// and connection, after one command per message.
function announcementCommands(
    vec<string> $messages,
    ?string $encoded,
): vec<Hacklar\QueuedCommand> {
    $commands = \HH\Lib\Vec\map(
        $messages,
        $message ==> new Hacklar\QueuedCommand(
            shape('name' => 'announce', 'payload' => $message),
        ),
    );
    foreach (
        $encoded is null ? vec[] : announcementMembersJson($encoded) as $member
    ) {
        if (!($member is dict<_, _>))
            throw
                new Hacklar\CommandUsageError('Each member must be an object');
        $message = $member['message'] ?? null;
        $queue = $member['queue'] ?? null;
        $connection = $member['connection'] ?? null;
        if (
            !($message is string) ||
            ($queue is nonnull && !($queue is string)) ||
            ($connection is nonnull && !($connection is string))
        )
            throw new Hacklar\CommandUsageError(
                'Expected a message and optional queue and connection names',
            );
        $commands[] = new Hacklar\QueuedCommand(
            shape('name' => 'announce', 'payload' => $message),
            $connection,
            $queue,
        );
    }
    if (C\is_empty($commands) || C\count($commands) > 100)
        throw new Hacklar\CommandUsageError('Expected between 1 and 100 jobs');
    return $commands;
}

/**
 * Binds the job batch services on the global container, as Laravel's
 * BusServiceProvider registers them on the application container: the
 * database batch repository over the job_batches table, the batch event
 * dispatcher, and a bus dispatcher when none is bound.
 */
function bindBatches(
    \Illuminate\Container\Container $services,
    \Illuminate\Database\Connection $db,
    \Illuminate\Bus\QueueResolver $queues,
): void {
    $services->singleton<\Illuminate\Bus\BatchRepository>(
        $_ ==> new \Illuminate\Bus\DatabaseBatchRepository(
            new \Illuminate\Bus\BatchFactory($queues),
            $db,
            'job_batches',
        ),
    );
    if (!$services->bound<\HackCompat\Bus\BatchEvents>())
        $services->singleton<\HackCompat\Bus\BatchEvents>(
            $_ ==> new \HackCompat\Bus\BatchEvents(),
        );
    if (!$services->bound<\Illuminate\Contracts\Bus\Dispatcher>())
        $services->singleton<\Illuminate\Contracts\Bus\Dispatcher>(
            $s ==> new \Illuminate\Bus\Dispatcher($queues, null, $s),
        );
}

function commands(
    \Illuminate\Database\Connection $db,
    ?WorkflowStoreSelection $workflow = null,
    bool $includeRouteFiles = true,
    ?Hacklar\WorkerEvents $workerEvents = null,
): \Illuminate\Console\Application {
    $log = logger();
    $clock = new Hacklar\Clock(setting('APP_TIMEZONE', 'UTC'));
    $queueRegistry = $workflow['connections'] ?? queueConnections();
    $pauseEvents = new Hacklar\QueuePauseEvents();
    $queueManager = $queueRegistry->manager()->usePauseState(
        new Hacklar\QueuePauseState($db, $clock),
        $pauseEvents->dispatcher,
    );
    $workerEvents ??= new Hacklar\WorkerEvents();
    $queueEvents = $workerEvents->dispatcher;
    $defaultJobs = () ==>
        jobs($db, null, null, false, $queueRegistry, null, null, $workflow)
            ->withDeliveryEvents($queueEvents);
    $services = new \Illuminate\Container\Container();
    $services->instance<\Illuminate\Database\Connection>($db);
    $services->instance<\Illuminate\Log\Logger>($log);
    $services->instance<Hacklar\WorkerEvents>($workerEvents);
    $services->instance<Hacklar\QueuePauseEvents>($pauseEvents);
    $services->instance<\Illuminate\Queue\QueueManager>($queueManager);
    $ticks = new Hacklar\Ticks($services, $log);
    $packages = packages();
    $packages->ticks($ticks);
    $console = (new \Illuminate\Console\Application($log))->withTicks($ticks);
    maintenance()->commands($console);
    $packages->commands($console, $db);
    foreach (vec['job', 'command'] as $kind)
        $console->interactive(
            'make:'.$kind.' [CLASS]',
            0,
            1,
            async ($args, $io) ==> {
                $class = $args[0] ?? null;
                if ($class is null) $class = await $io->ask('Class name');
                $result = await (new \Illuminate\Process\Factory())->run(
                    vec[__DIR__.'/../bin/scaffold', $kind, $class],
                );
                invariant($result->successful(), '%s', $result->errorOutput());
                await $io->out($result->output());
            },
        );
    $console->options(
        'storage:url KEY TTL_SECONDS [GET|PUT] [--disk=DISK]',
        2,
        3,
        dict['disk' => Hacklar\OptionType::VALUE],
        async $input ==> {
            $args = $input->arguments;
            $method = $args[2] ?? 'GET';
            $ttl = Hacklar\Value::integer($args[1]);
            invariant(
                ($method === 'GET' || $method === 'PUT') &&
                    $ttl > 0 &&
                    $ttl <= 604800,
                'Invalid storage URL options',
            );
            $name = $input->option('disk');
            $disk = disk($name);
            if ($disk is \Illuminate\Filesystem\AwsS3V3Adapter)
                $url = await $disk->temporaryUrl($args[0], $method, $ttl);
            else
                $url = application($db)->signedRoute(
                    $method === 'GET' ? 'storage.download' : 'storage.upload',
                    dict['key' => $args[0]],
                    \time() + $ttl,
                    $name is null ? dict[] : dict['disk' => $name],
                );
            await $input->io->line($url);
        },
    );
    $console->interactive('storage:public-url KEY [DISK]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        invariant(
            setting('FILESYSTEM_ENCRYPT', '0') !== '1',
            'Encrypted disks require temporary URLs',
        );
        await $io->line(
            await storageDisks()->publicUrl($args[0], $args[1] ?? null),
        );
    });
    $console->interactive('route:list', 0, 0, async ($_, $io) ==> {
        $routes = Hacklar\RouteRows::fromRoutes(application($db)->routes());
        await $io->out((\json_encode($routes) as string)."\n");
    });
    if ($includeRouteFiles)
        \App\Routes\console($console, $services);
    $console->command(
        'storage:put KEY VALUE [DISK]',
        2,
        3,
        $args ==> disk($args[2] ?? null)->write($args[0], $args[1]),
    );
    foreach (vec['copy', 'move'] as $operation) {
        $console->options(
            'storage:'.
            $operation.
            ' SOURCE DESTINATION [--from=DISK] [--to=DISK]',
            2,
            2,
            dict[
                'from' => Hacklar\OptionType::VALUE,
                'to' => Hacklar\OptionType::VALUE,
            ],
            async $input ==> {
                $name = $input->option('from') ??
                    setting('FILESYSTEM_DISK', 'local');
                $target = $input->option('to') ?? $name;
                $from = disk($name);
                $to = $target === $name ? $from : disk($target);
                await Hacklar\FileTransfer::copy(
                    $from,
                    $input->arguments[0],
                    $to,
                    $input->arguments[1],
                    $operation === 'move',
                );
            },
        );
    }
    $console->interactive('storage:stat KEY [DISK]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        await $io->out(
            (
                \json_encode(await disk($args[1] ?? null)->stat($args[0]))
                    as string
            ).
            "\n",
        );
    });
    $console->options(
        'storage:list [DIRECTORY] [--recursive] [--directories] [--disk=DISK]',
        0,
        1,
        dict[
            'recursive' => Hacklar\OptionType::FLAG,
            'directories' => Hacklar\OptionType::FLAG,
            'disk' => Hacklar\OptionType::VALUE,
        ],
        async $input ==> {
            $disk = disk($input->option('disk'));
            $directory = $input->arguments[0] ?? '';
            $recursive = $input->flag('recursive');
            if ($input->flag('directories'))
                $paths = await $disk->directories($directory, $recursive);
            else $paths = await $disk->files($directory, $recursive);
            await $input->io->line(\json_encode($paths) as string);
        },
    );
    $console->command(
        'storage:mkdir DIRECTORY [DISK]',
        1,
        2,
        $args ==> disk($args[1] ?? null)->makeDirectory($args[0]),
    );
    $console->interactive(
        'storage:is-directory DIRECTORY [DISK]',
        1,
        2,
        async ($args, $io) ==> {
            $exists = await disk($args[1] ?? null)->directoryExists($args[0]);
            await $io->line($exists ? 'true' : 'false');
        },
    );
    $console->command(
        'storage:rmdir DIRECTORY [DISK]',
        1,
        2,
        $args ==> disk($args[1] ?? null)->deleteDirectory($args[0]),
    );
    $console->command(
        'storage:write KEY [DISK]',
        1,
        2,
        $args ==> disk($args[1] ?? null)->writeStream(
            $args[0],
            \HH\Lib\IO\request_input(),
        ),
    );
    $console->interactive('storage:get KEY [DISK]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        $source = await disk($args[1] ?? null)->readStream($args[0]);
        if ($source is null) return;
        using $source->closeWhenDisposed();
        while (true) {
            $chunk = await $source->readAllowPartialSuccessAsync(65536);
            if ($chunk === '') break;
            await $io->out($chunk);
        }
    });
    $console->command(
        'storage:delete KEY [DISK]',
        1,
        2,
        $args ==> disk($args[1] ?? null)->delete($args[0]),
    );
    // Laravel's scheduler. Its mutexes and signals use the cache; jobs go
    // through the bus to the queue; Artisan commands run in this process.
    $cache = cacheManager($db);
    $schedulerServices = new \Illuminate\Container\Container();
    $schedulerServices->instance<\Illuminate\Contracts\Cache\Factory>($cache);
    $schedulerServices->instance<\Illuminate\Cache\Repository>($cache->store());
    $schedulerServices->instance<\Illuminate\Console\Application>($console);
    $schedulerServices->instance<\Illuminate\Contracts\Bus\Dispatcher>(
        new \Illuminate\Bus\Dispatcher(
            ($connection, $queue) ==> jobs(
                $db,
                $queue,
                $connection,
                false,
                $queueRegistry,
                null,
                null,
                $workflow,
            )->withDeliveryEvents($queueEvents),
        ),
    );
    $schedule =
        new \Illuminate\Console\Scheduling\Schedule(null, $schedulerServices);
    $schedule->job(new Hacklar\QueuedCommand(shape(
        'name' => 'announce',
        'payload' => 'Hourly update',
    )))
        ->name('hourly-announcement')
        ->cron(setting('SCHEDULE_ANNOUNCEMENT_CRON', '0 * * * *'))
        ->onOneServer();
    $packages->schedule($schedule);
    $environment = new ConsoleEnvironment();
    $timezone = setting('APP_TIMEZONE', 'UTC');
    (
        new \Illuminate\Console\Scheduling\ScheduleRunCommand(
            $schedule,
            $cache->store(),
            $environment,
            $schedulerServices,
            $log,
        )
    )->register($console);
    (new \Illuminate\Console\Scheduling\ScheduleWorkCommand())->register(
        $console,
    );
    (
        new \Illuminate\Console\Scheduling\ScheduleListCommand(
            $schedule,
            $timezone,
        )
    )->register($console);
    (
        new \Illuminate\Console\Scheduling\ScheduleTestCommand(
            $schedule,
            $schedulerServices,
        )
    )->register($console);
    (
        new \Illuminate\Console\Scheduling\ScheduleFinishCommand(
            $schedule,
            $schedulerServices,
        )
    )->register($console);
    (
        new \Illuminate\Console\Scheduling\ScheduleInterruptCommand(
            $cache->store(),
        )
    )->register($console);
    (
        new \Illuminate\Console\Scheduling\SchedulePauseCommand(
            $cache->store(),
            $schedule->eventDispatcher(),
        )
    )->register($console);
    (
        new \Illuminate\Console\Scheduling\ScheduleResumeCommand(
            $cache->store(),
            $schedule->eventDispatcher(),
        )
    )->register($console);
    (new \Illuminate\Console\Scheduling\ScheduleClearCacheCommand($schedule))
        ->register($console);
    $queueOptions = dict[
        'queue' => Hacklar\OptionType::VALUE,
        'connection' => Hacklar\OptionType::VALUE,
    ];
    $workflowEvents = workflowEvents($packages, $log);
    $selectedQueue = (\Illuminate\Console\CommandInput $input) ==> jobs(
        $db,
        $input->option('queue'),
        $input->option('connection'),
        false,
        $queueRegistry,
        $workflowEvents,
        null,
        $workflow,
    )->withDeliveryEvents($queueEvents);
    $selectedFailures = (\Illuminate\Console\CommandInput $input) ==>
        $selectedQueue($input)->failedJobs();
    $filter = (?string $text) ==> {
        if ($text is null) return dict[];
        $pair = Str\split($text, '=', 2);
        if (C\count($pair) !== 2 || $pair[0] === '')
            throw new Hacklar\CommandUsageError(
                'Expected --attribute=name=value',
            );
        return dict[$pair[0] => $pair[1]];
    };
    $console->options(
        'workflow:start MESSAGE [IDEMPOTENCY_KEY] [--unique=KEY] [--attribute=NAME=VALUE] [--purge-when-finished] [--queue=NAME] [--connection=DRIVER]',
        1,
        2,
        \HH\Lib\Dict\merge($queueOptions, dict[
            'attribute' => Hacklar\OptionType::VALUE,
            'purge-when-finished' => Hacklar\OptionType::FLAG,
            'unique' => Hacklar\OptionType::VALUE,
        ]),
        async $input ==> {
            $once = $input->arguments[1] ?? null;
            $unique = $input->option('unique');
            if ($once is nonnull && $unique is nonnull)
                throw new Hacklar\CommandUsageError(
                    'Choose an idempotency key or --unique',
                );
            $queue = $selectedQueue($input);
            $message = $input->arguments[0];
            $attributes = $filter($input->option('attribute'));
            $purge = $input->flag('purge-when-finished');
            if ($unique is nonnull) {
                $started = await $queue->startUnique(
                    'approval',
                    $unique,
                    $message,
                    $attributes,
                    $purge,
                );
                $id = $started['id'];
            } else {
                $id = await $queue->startWorkflow(
                    'approval',
                    $message,
                    $once,
                    $attributes,
                    $purge,
                );
            }
            await $input->io->line($id);
        },
    );
    $console->interactive('workflow:show ID', 1, 1, async ($args, $io) ==> {
        await $io->out(
            (
                \json_encode(await $defaultJobs()->inspectWorkflow($args[0]))
                    as string
            ).
            "\n",
        );
    });
    $console->options(
        'workflow:start-token TOKEN MESSAGE [--queue=NAME] [--connection=DRIVER]',
        2,
        2,
        $queueOptions,
        async $input ==> {
            list($token, $message) = $input->arguments;
            $id = await $selectedQueue($input)->startWorkflow(
                'approval.token',
                \json_encode(vec[$message, $token]) as string,
                null,
                dict[],
                false,
                null,
                vec[$token],
            );
            await $input->io->line($id);
        },
    );
    $console->interactive(
        'workflow:resume-token TOKEN VALUE [MESSAGE_ID]',
        2,
        3,
        async ($args, $io) ==> {
            $result = await $defaultJobs()->resumeWorkflow(
                $args[0],
                $args[1],
                $args[2] ?? null,
            );
            await $io->line(\json_encode($result) as string);
        },
    );
    $console->interactive('workflow:waiting-token TOKEN', 1, 1, async (
        $args,
        $io,
    ) ==> {
        await $io->line(
            \json_encode(await $defaultJobs()->waitingWorkflow($args[0]))
                as string,
        );
    });
    $console->interactive(
        'workflow:webhook-url TOKEN TTL_SECONDS',
        2,
        2,
        async ($args, $io) ==> {
            $ttl = Hacklar\Value::integer($args[1]);
            if ($ttl <= 0 || $ttl > 31536000)
                throw new Hacklar\CommandUsageError('Invalid URL lifetime');
            $owner = await $defaultJobs()->workflowTokenOwner($args[0]);
            if ($owner is null)
                throw new Hacklar\CommandUsageError(
                    'No active workflow owns the token',
                );
            await $io->line(\Laravel\Workflow\WorkflowWebhook::url(
                application($db, null, $workflow),
                $owner,
                $args[0],
                \time() + $ttl,
            ));
        },
    );
    $console->interactive(
        'workflow:token-url TOKEN VALUE TTL_SECONDS',
        3,
        3,
        async ($args, $io) ==> {
            $ttl = Hacklar\Value::integer($args[2]);
            invariant($ttl > 0 && $ttl <= 31536000, 'Invalid URL lifetime');
            $owner = await $defaultJobs()->workflowTokenOwner($args[0]);
            if ($owner is null)
                throw new Hacklar\CommandUsageError(
                    'No active workflow owns the token',
                );
            await $io->line(
                application($db, null, $workflow)->signedRoute(
                    'workflow.token.resume',
                    dict['id' => $owner],
                    \time() + $ttl,
                    dict[
                        'token' => $args[0],
                        'value_hash' => \hash('sha256', $args[1]) as string,
                        'request_id' =>
                            SecureRandom\string(48, '0123456789abcdef'),
                    ],
                ),
            );
        },
    );
    $console->options(
        'workflow:list [LIMIT] [--attribute=NAME=VALUE] [--status=STATUS] [--name=NAME]',
        0,
        1,
        dict[
            'attribute' => Hacklar\OptionType::VALUE,
            'status' => Hacklar\OptionType::VALUE,
            'name' => Hacklar\OptionType::VALUE,
        ],
        async $input ==> {
            await $input->io->out(
                (
                    \json_encode(await $defaultJobs()->recentWorkflows(
                        (int)($input->arguments[0] ?? '100'),
                        $filter($input->option('attribute')),
                        $input->option('status'),
                        $input->option('name'),
                    )) as string
                ).
                "\n",
            );
        },
    );
    $console->options(
        'workflow:recover [--limit=N] [--grace=SECONDS] [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge($queueOptions, dict[
            'limit' => Hacklar\OptionType::VALUE,
            'grace' => Hacklar\OptionType::VALUE,
        ]),
        async $input ==> {
            $limit = $input->integerBetween('limit', 100, 1, 1000);
            $grace = $input->integerBetween('grace', 120, 60, 86400);
            $count =
                await $selectedQueue($input)->recoverWorkflows($limit, $grace);
            await $input->io->line((string)$count);
        },
    );
    $console->options(
        'workflow:retry ID [--queue=NAME] [--connection=DRIVER]',
        1,
        1,
        $queueOptions,
        async $input ==> {
            if (
                !await $selectedQueue($input)->retryWorkflow(
                    $input->arguments[0],
                )
            )
                throw new Hacklar\CommandUsageError(
                    'No retryable workflow on this queue',
                );
        },
    );
    $console->options(
        'workflow:prune [--hours=N]',
        0,
        0,
        dict['hours' => Hacklar\OptionType::VALUE],
        async $input ==> {
            $age = $input->integerBetween('hours', 24, 0, 2147483647);
            await $input->io->out(
                (string)(
                    await $defaultJobs()->pruneWorkflows(\time() - $age * 3600)
                ).
                "\n",
            );
        },
    );
    $console->options(
        'workflow:cancel ID [--reason=TEXT]',
        1,
        1,
        dict['reason' => Hacklar\OptionType::VALUE],
        async $input ==> {
            invariant(
                await $defaultJobs()->cancelWorkflow(
                    $input->arguments[0],
                    $input->option('reason'),
                ),
                'No cancellable workflow with that ID',
            );
        },
    );
    $console->command(
        'workflow:deliver ID INBOX MESSAGE_ID CONTENTS',
        4,
        4,
        async $args ==> {
            await $defaultJobs()->deliverWorkflow(
                $args[0],
                $args[1],
                $args[2],
                $args[3],
            );
        },
    );
    $console->interactive(
        'workflow:resume-url ID SIGNAL TTL_SECONDS',
        3,
        3,
        async ($args, $io) ==> {
            $ttl = Hacklar\Value::integer($args[2]);
            invariant($ttl > 0 && $ttl <= 31536000, 'Invalid URL lifetime');
            invariant(
                await $defaultJobs()->workflowExists($args[0]),
                'Unknown workflow run',
            );
            await $io->out(
                application($db, null, $workflow)->signedRoute(
                    'workflow.resume',
                    dict['id' => $args[0], 'signal' => $args[1]],
                    \time() + $ttl,
                ).
                "\n",
            );
        },
    );
    $console->command('workflow:signal ID DECISION', 2, 2, async $args ==> {
        await $defaultJobs()->signalWorkflow($args[0], 'decision', $args[1]);
    });
    $console->command(
        'broadcast:send CHANNEL EVENT JSON [EXCLUDE_SOCKET]',
        3,
        4,
        async $args ==> {
            $error = null;
            $data = \json_decode_with_error(
                $args[2],
                inout $error,
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            );
            invariant($error is null, 'Expected JSON event data');
            invariant($data is dict<_, _>, 'Expected a JSON object');
            $payload = dict[];
            foreach ($data as $key => $value)
                $payload[(string)$key] = $value;
            $socket = $args[3] ?? null;
            if ($socket is nonnull) $payload['socket'] = $socket;
            await broadcasting($db)->connection('reverb')
                ->broadcast(vec[$args[0]], $args[1], $payload);
        },
    );
    $console->options(
        'announce MESSAGE [DELAY_SECONDS] [--queue=NAME] [--connection=DRIVER]',
        1,
        2,
        $queueOptions,
        async $input ==> {
            $delay = $input->arguments[1] ?? '0';
            if ((string)(int)$delay !== $delay || (int)$delay < 0)
                throw new Hacklar\CommandUsageError(
                    'Delay must be a nonnegative integer',
                );
            await $input->io->line(await $selectedQueue($input)->push(
                'announce',
                $input->arguments[0],
                (int)$delay,
            ));
        },
    );
    $console->options(
        'announce:bulk MESSAGE... [--queue=NAME] [--connection=DRIVER]',
        1,
        1000,
        $queueOptions,
        async $input ==> {
            $ids = await $selectedQueue($input)->pushMany(\HH\Lib\Vec\map(
                $input->arguments,
                $message ==> shape('name' => 'announce', 'payload' => $message),
            ));
            await $input->io->line(\json_encode($ids) as string);
        },
    );
    $batchQueues = (?string $connection, ?string $lane) ==> jobs(
        $db,
        $lane,
        $connection,
        false,
        $queueRegistry,
        $workflowEvents,
        null,
        $workflow,
    )->withDeliveryEvents($queueEvents);
    $batchServices = \Illuminate\Container\Container::getInstance();
    bindBatches($batchServices, $db, $batchQueues);
    $bus = new \Illuminate\Bus\Dispatcher(
        $batchQueues,
        $queueManager->queueRoutes(),
        $batchServices,
    );
    $batches = () ==> $batchServices->get<\Illuminate\Bus\BatchRepository>();
    $console->options(
        'queue:batch MESSAGE... [--name=NAME] [--allow-failures] [--queue=NAME] [--connection=DRIVER]',
        1,
        100,
        \HH\Lib\Dict\merge(
            $queueOptions,
            dict[
                'name' => Hacklar\OptionType::VALUE,
                'allow-failures' => Hacklar\OptionType::FLAG,
            ],
        ),
        async $input ==> {
            $batch = $bus->batch(announcementCommands($input->arguments, null))
                ->name($input->option('name') ?? '')
                ->allowFailures($input->flag('allow-failures'));
            $connection = $input->option('connection');
            if ($connection is nonnull) $batch->onConnection($connection);
            $queue = $input->option('queue');
            if ($queue is nonnull) $batch->onQueue($queue);
            await $input->io->line((await $batch->dispatch())->id);
        },
    );
    $console->options(
        'queue:batch-add ID MESSAGE...',
        2,
        101,
        dict[],
        async $input ==> {
            $batch = await $bus->findBatch($input->arguments[0]);
            if ($batch is null)
                throw new Hacklar\CommandUsageError('No batch with that ID');
            await $batch->add(announcementCommands(
                \HH\Lib\Vec\drop($input->arguments, 1),
                null,
            ));
        },
    );
    $console->options(
        'queue:chain [MESSAGE...] [--members=JSON] [--queue=NAME] [--connection=DRIVER]',
        0,
        100,
        \HH\Lib\Dict\merge(
            $queueOptions,
            dict['members' => Hacklar\OptionType::VALUE],
        ),
        async $input ==> {
            $result = await $bus->chain(
                announcementCommands(
                    $input->arguments,
                    $input->option('members'),
                ),
            )
                ->onConnection($input->option('connection'))
                ->onQueue($input->option('queue'))
                ->dispatch();
            await $input->io->line($result['job_id'] ?? '');
        },
    );
    $console->interactive(
        'queue:batch-status ID',
        1,
        1,
        async ($args, $io) ==> {
            $batch = await $batches()->find($args[0]);
            if ($batch is null)
                throw new Hacklar\CommandUsageError('No batch with that ID');
            await $io->line(\json_encode($batch->toArray()) as string);
        },
    );
    $console->command('queue:batch-cancel ID', 1, 1, async $args ==> {
        $batch = await $batches()->find($args[0]);
        invariant($batch is nonnull, 'No batch with that ID');
        await $batch->cancel();
    });
    (new \Illuminate\Queue\Console\PruneBatchesCommand($batches()))
        ->register($console);
    (
        new \Illuminate\Queue\Console\RetryBatchCommand(
            $batches(),
            ($id, $batch) ==> {
                $connection = $batch->options['connection'] ?? null;
                $queue = $batch->options['queue'] ?? null;
                return $batchQueues(
                    $connection is string ? $connection : null,
                    $queue is string ? $queue : null,
                )->failedJobs()->retry($id);
            },
        )
    )->register($console);
    $controls = new \Laravel\Feature\FeatureFlags($db);
    $scope = (string $connection, string $name) ==> $connection.':'.$name;
    $operatingScope = (\Illuminate\Console\CommandInput $input) ==> {
        $name = $input->option('queue');
        $connection = $input->option('connection');
        if ($name is null && $connection is null) return null;
        list($resolved, $lane) = $queueRegistry->select($connection, $name);
        return $scope($resolved, $lane);
    };
    $pauseOptions = \HH\Lib\Dict\merge(
        $queueOptions,
        dict['all' => Hacklar\OptionType::FLAG],
    );
    $pauseTarget = (\Illuminate\Console\CommandInput $input) ==> {
        if ($input->flag('all')) return null;
        $target = $input->arguments[0] ?? null;
        $name = $input->option('queue');
        $connection = $input->option('connection');
        if ($target is nonnull) {
            if ($name is nonnull)
                throw new Hacklar\CommandUsageError(
                    'Specify the queue as an argument or with --queue',
                );
            $parts = Str\split($target, ':', 2);
            $name = $parts[1] ?? $parts[0];
            if (C\count($parts) === 2) {
                if ($connection is nonnull)
                    throw new Hacklar\CommandUsageError(
                        'The queue argument already declares a connection',
                    );
                $connection = $parts[0];
            }
        }
        return $name is null && $connection is null
            ? null
            : $queueRegistry->select($connection, $name);
    };
    $console->options(
        'queue:pause [CONNECTION:QUEUE] [--queue=NAME] [--connection=DRIVER] [--all]',
        0,
        1,
        $pauseOptions,
        async $input ==> {
            $target = $pauseTarget($input);
            if ($target is null) await $queueManager->pauseAll();
            else await $queueManager->pause($target[0], $target[1]);
        },
    );
    $console->options(
        'queue:resume [CONNECTION:QUEUE] [--queue=NAME] [--connection=DRIVER] [--all]',
        0,
        1,
        $pauseOptions,
        async $input ==> {
            $target = $pauseTarget($input);
            if ($target is null) await $queueManager->resumeAll();
            else await $queueManager->resume($target[0], $target[1]);
        },
    );
    $console->options(
        'queue:restart [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        $input ==> $controls->put(
            'system.queue.restart',
            \bin2hex(\HH\Lib\SecureRandom\string(24)),
            $operatingScope($input),
        ),
    );
    $console->options(
        'queue:work [--once] [--stop-when-empty] [--stop-when-empty-for=SECONDS] [--max-jobs=N] [--concurrency=N] [--max-time=SECONDS] [--sleep=SECONDS] [--rest=SECONDS] [--memory=LIMIT] [--timeout=SECONDS] [--tries=N] [--backoff=SECONDS,...] [--force] [--queue=NAME,...] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge($queueOptions, dict[
            'once' => Hacklar\OptionType::FLAG,
            'stop-when-empty' => Hacklar\OptionType::FLAG,
            'stop-when-empty-for' => Hacklar\OptionType::VALUE,
            'max-jobs' => Hacklar\OptionType::VALUE,
            'concurrency' => Hacklar\OptionType::VALUE,
            'max-time' => Hacklar\OptionType::VALUE,
            'sleep' => Hacklar\OptionType::VALUE,
            'rest' => Hacklar\OptionType::VALUE,
            'memory' => Hacklar\OptionType::VALUE,
            'timeout' => Hacklar\OptionType::VALUE,
            'tries' => Hacklar\OptionType::VALUE,
            'backoff' => Hacklar\OptionType::VALUE,
            'force' => Hacklar\OptionType::FLAG,
        ]),
        async $input ==> {
            $once = $input->flag('once');
            $drain = $input->flag('stop-when-empty');
            $idleLimit =
                $input->integerBetween('stop-when-empty-for', 0, 0, 2147483647);
            $limit = $input->integerBetween('max-jobs', 0, 1, \PHP_INT_MAX);
            $width = $input->integerBetween('concurrency', 1, 1, 256);
            $duration = $input->integerBetween('max-time', 0, 1, 2147483647);
            $sleep = $input->integerBetween('sleep', -1, 0, 86400);
            $rest = $input->integerBetween('rest', 0, 0, 86400);
            $timeout = $input->integerBetween('timeout', -1, 0, 2147483647);
            $tries = $input->integerBetween('tries', -1, 0, 2147483647);
            $backoff = vec[];
            $delayList = $input->option('backoff');
            if ($delayList is nonnull) {
                foreach (Str\split($delayList, ',') as $delay) {
                    $seconds = (int)$delay;
                    if (
                        (string)$seconds !== $delay ||
                        $seconds < 0 ||
                        $seconds > 2147483647
                    )
                        throw new Hacklar\CommandUsageError(
                            'Invalid --backoff value',
                        );
                    $backoff[] = $seconds;
                }
            }
            $memory = $input->option('memory');
            if (
                $memory is nonnull &&
                !Regex\matches(
                    $memory,
                    re'/^(?:[0-9]+|[0-9]+(?:\.[0-9]+)?%)$/D',
                )
            ) {
                throw new Hacklar\CommandUsageError('Invalid --memory value');
            }
            $options = new WorkerOptions(
                $sleep < 0 ? 0.5 : $sleep,
                $drain,
                $limit,
                $duration,
                $width,
                $once,
                $idleLimit,
                $memory ?? 128,
                $rest,
                $input->flag('force'),
                $timeout < 0 ? null : $timeout,
                $tries < 0 ? null : $tries,
                $backoff,
            );
            $startedAt = (float)\microtime(true);
            $sequence = $input->option('queue');
            list($connection, $defaultQueue) =
                $queueRegistry->select($input->option('connection'));
            $names = $sequence is null
                ? vec[$defaultQueue]
                : vec(keyset(Str\split($sequence, ',')));
            $shortPoll = C\count($names) > 1;
            $events = $queueEvents;
            $queues = dict[];
            foreach ($names as $name) {
                $queue = jobs(
                    $db,
                    $name,
                    $connection,
                    $shortPoll,
                    $queueRegistry,
                    $workflowEvents,
                    null,
                    $workflow,
                )->withDeliveryEvents($events);
                $queues[$name] = () ==> $queue->workOne();
            }
            $worker = new Worker(
                () ==> maintenance()->response() is nonnull,
                ($driver, $lane) ==> $queueManager->isPaused($driver, $lane),
                ($driver, $lane) ==> $controls->value(
                    'system.queue.restart',
                    $lane is null ? null : $scope($driver, $lane),
                ),
                $events,
                ($driver, $names) ==>
                    $queueManager->getPausedQueues($driver, $names),
            );
            await $ticks->run(
                Hacklar\TickHost::worker($connection, $names),
                async $tickScope ==> {
                    $running = () ==> $tickScope->running();
                    $pause = (int $milliseconds) ==>
                        $tickScope->pause($milliseconds);
                    if ($once) {
                        await $worker->runNextJob(
                            $connection,
                            $queues,
                            $options,
                            $running,
                            $pause,
                        );
                        return;
                    }
                    $status = await $worker->daemon(
                        $connection,
                        $queues,
                        $options,
                        $running,
                        $pause,
                        $startedAt,
                        () ==> $tickScope->stop(),
                    );
                    if ($status !== Worker::EXIT_SUCCESS) {
                        throw new Hacklar\CommandFailed(
                            'Queue worker exceeded its memory limit',
                            $status,
                        );
                    }
                },
            );
        },
    );
    $console->interactive('queue:prune-payloads', 0, 0, async ($_, $io) ==> {
        $result = await $db->execute(
            Hacklar\Sql::raw('DELETE FROM lara_sqs_payloads WHERE expires <= ')
                ->then(Hacklar\Sql::value(\time())),
        );
        await $io->out((string)$result['affected']."\n");
    });
    $console->options(
        'queue:clear [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        async $input ==> {
            $removed = await $selectedQueue($input)->clear();
            await $input->io
                ->line($removed is null ? 'Purge requested' : (string)$removed);
        },
    );
    $console->options(
        'queue:status [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        async $input ==> {
            await $input->io
                ->line(
                    \json_encode(await $selectedQueue($input)->status())
                        as string,
                );
        },
    );
    $console->options(
        'queue:failed [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        async $input ==> {
            $rows = await $selectedFailures($input)->summaries();
            await $input->io->line(\json_encode($rows) as string);
        },
    );
    $console->options(
        'queue:forget ID [--queue=NAME] [--connection=DRIVER]',
        1,
        1,
        $queueOptions,
        async $input ==> {
            if (!await $selectedFailures($input)->forget($input->arguments[0]))
                throw new Hacklar\CommandFailed('No failed job with that ID');
        },
    );
    $console->options(
        'queue:flush [--hours=N] [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge(
            $queueOptions,
            dict['hours' => Hacklar\OptionType::VALUE],
        ),
        async $input ==> {
            $age = $input->integerBetween('hours', 0, 0, 2147483647);
            $count = await $selectedFailures($input)->flush($age);
            await $input->io->line((string)$count);
        },
    );
    $console->options(
        'queue:prune-failed [--hours=N] [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge(
            $queueOptions,
            dict['hours' => Hacklar\OptionType::VALUE],
        ),
        async $input ==> {
            $age = $input->integerBetween('hours', 24, 0, 2147483647);
            $count =
                await (new \Illuminate\Queue\Console\PruneFailedJobsCommand())
                    ->handle($selectedFailures($input), $age);
            await $input->io->line((string)$count.' entries deleted.');
        },
    );
    $console->options(
        'queue:retry [ID...] [--queue=NAME] [--connection=DRIVER]',
        0,
        \PHP_INT_MAX,
        $queueOptions,
        async $input ==> {
            $jobs = $selectedFailures($input);
            $ids = $input->arguments;
            $queue = $input->option('queue');
            if ($ids === vec['all'] || ($ids === vec[] && $queue is nonnull))
                $ids = await $jobs->ids($queue);
            if ($ids === vec[])
                await $input->io->line('No retryable jobs found.');
            foreach (keyset($ids) as $id) {
                if (!await $jobs->retry($id)) {
                    $message = 'Unable to find failed job with ID ['.$id.'].';
                    await $input->io->error($message);
                }
            }
        },
    );
    $console->command(
        'notify CHANNEL RECIPIENT SUBJECT TEXT',
        4,
        4,
        async $args ==> {
            await notifications(\Illuminate\Container\Container::getInstance())
                ->sendNow(
                    (new \Illuminate\Notifications\AnonymousNotifiable())
                        ->route($args[0], $args[1]),
                    new TextNotification(vec[$args[0]], $args[2], $args[3]),
                );
        },
    );
    $console->command('slack:post CHANNEL REVIEW', 2, 2, async $args ==> {
        await slackBot(new Hacklar\CurlClient(), new Hacklar\Clock())->post(
            \Laravel\Slack\Route::channel($args[0]),
            slackReviewMessage($args[1]),
        );
    });
    $console->interactive(
        'notify:queue CHANNEL RECIPIENT SUBJECT TEXT',
        4,
        4,
        async ($args, $io) ==> {
            await $io->out(
                (
                    await notificationJob($args)->enqueue(
                        $defaultJobs(),
                        $db,
                        notifications(
                            \Illuminate\Container\Container::getInstance(),
                        )->queuedNotifications(),
                    )
                ).
                "\n",
            );
        },
    );
    $console->command('feature:set NAME on|off [SCOPE]', 2, 3, async $args ==> {
        invariant(
            $args[1] === 'on' || $args[1] === 'off',
            'Expected on or off',
        );
        await (new \Laravel\Feature\FeatureFlags($db))->set(
            $args[0],
            $args[1] === 'on',
            $args[2] ?? null,
        );
    });
    $console->interactive('feature:value NAME [SCOPE]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        await $io->out(
            (
                \json_encode(
                    await (new \Laravel\Feature\FeatureFlags($db))->value(
                        $args[0],
                        $args[1] ?? null,
                    ),
                ) as string
            ).
            "\n",
        );
    });
    $console->command('feature:forget NAME [SCOPE]', 1, 2, async $args ==> {
        await (new \Laravel\Feature\FeatureFlags($db))->forget(
            $args[0],
            $args[1] ?? null,
        );
    });
    $console->interactive('feature:get NAME [SCOPE]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        await $io->out(
            await (new \Laravel\Feature\FeatureFlags($db))->enabled(
                $args[0],
                $args[1] ?? null,
            )
                ? "on\n"
                : "off\n",
        );
    });
    $console->command('auth:prune', 0, 0, async $_ ==> {
        foreach (
            vec[
                'lara_sessions',
                'lara_remember',
                'lara_account_email_changes',
                'lara_oauth_states',
                'lara_api_tokens',
                'lara_form_flash',
            ] as $table
        ) {
            await $db->execute(
                Hacklar\Sql::raw('DELETE FROM ')
                    ->then(Hacklar\Sql::identifier($table))
                    ->then(Hacklar\Sql::raw(' WHERE expires <= '))
                    ->then(Hacklar\Sql::value(\time())),
            );
        }
    });
    databaseCommands($console, $db, $workflow);
    return $console;
}

/**
 * Registers Laravel's database commands over the example's connection and
 * migration manifest. db:seed runs the registered seeders: DatabaseSeeder
 * runs them all, or name one. The SQL workflow store's migrations run after
 * the migrate command and are listed after migrate:status.
 */
function databaseCommands(
    \Illuminate\Console\Application $console,
    \Illuminate\Database\Connection $db,
    ?WorkflowStoreSelection $workflow,
): void {
    $connections = new \Illuminate\Database\DatabaseManager();
    $connections->add('default', $db, null);
    $repository =
        new \Illuminate\Database\Migrations\DatabaseMigrationRepository($db);
    $migrator = new \Illuminate\Database\Migrations\Migrator($repository, $db);
    $manifest = migrations($db->dialect());
    $seeders = dict[];
    foreach (
        \HH\Lib\Dict\merge(
            dict['users' => seedUsers<>],
            packages()->seeders(),
        ) as $name => $seed
    )
        $seeders[$name] = () ==> new \HackCompat\Database\CallbackSeeder($seed);
    $all = \HH\Lib\Vec\keys($seeders);
    $seeders['DatabaseSeeder'] = () ==> new \HackCompat\Database\CallbackSeeder(
        async $tx ==> {
            foreach ($all as $name)
                await $seeders[$name]()->invoke($tx);
        },
    );
    $creator = new \Illuminate\Database\Migrations\MigrationCreator(
        new \Illuminate\Filesystem\Filesystem(),
    );
    $creator->afterCreate(($_table, $_path) ==> {
        $result = \HH\Asio\join(
            (new \Illuminate\Process\Factory())->run(
                vec[__DIR__.'/../bin/migration', '--refresh'],
            ),
        );
        invariant($result->successful(), '%s', $result->errorOutput());
    });
    $dumps = __DIR__.'/../database/dumps';
    (
        new \Illuminate\Database\Console\Migrations\InstallCommand($repository)
    )->register($console);
    (
        new \Illuminate\Database\Console\Migrations\MigrateCommand(
            $migrator,
            $manifest,
            null,
            $dumps.'/default-schema.sql',
        )
    )->register($console);
    (
        new \Illuminate\Database\Console\Migrations\StatusCommand(
            $migrator,
            $manifest,
        )
    )->register($console);
    (
        new \Illuminate\Database\Console\Migrations\RollbackCommand(
            $migrator,
            $manifest,
        )
    )->register($console);
    (
        new \Illuminate\Database\Console\Migrations\ResetCommand(
            $migrator,
            $manifest,
        )
    )->register($console);
    (new \Illuminate\Database\Console\Migrations\RefreshCommand())->register(
        $console,
    );
    (
        new \Illuminate\Database\Console\Migrations\FreshCommand($migrator)
    )->register($console);
    (
        new \Illuminate\Database\Console\Migrations\MigrateMakeCommand(
            $creator,
            __DIR__.'/migrations',
        )
    )->register($console);
    (
        new \Illuminate\Database\Console\Seeds\SeedCommand($seeders, $db)
    )->register($console);
    (new \Illuminate\Database\Console\WipeCommand($connections))->register(
        $console,
    );
    (new \Illuminate\Database\Console\ShowCommand($connections))->register(
        $console,
    );
    (new \Illuminate\Database\Console\TableCommand($connections))->register(
        $console,
    );
    (new \Illuminate\Database\Console\MonitorCommand($connections))->register(
        $console,
    );
    (
        new \Illuminate\Database\Console\DumpCommand($connections, $dumps)
    )->register($console);
    $store = $workflow['database'] ?? null;
    if ($store is null) return;
    $console->events()->listen(async $event ==> {
        if (
            !($event is \Illuminate\Console\Events\CommandFinished) ||
            $event->exitCode !== 0
        )
            return;
        if ($event->command === 'migrate') {
            $ids = await \Illuminate\Database\Migrations\Migrator::run(
                $store,
                workflowMigrations($store->dialect()),
            );
            if (C\is_empty($ids))
                await $event->output->line('Workflow store already migrated');
            else
                foreach ($ids as $id)
                    await $event->output->line('Workflow applied '.$id);
        } else if ($event->command === 'migrate:status') {
            foreach (
                await \Illuminate\Database\Migrations\Migrator::status(
                    $store,
                    workflowMigrations($store->dialect()),
                ) as $id => $applied
            )
                await $event->output->line(
                    ($applied ? 'Workflow applied ' : 'Workflow pending ').$id,
                );
        }
    });
}

// The queued job of notify:queue CHANNEL RECIPIENT SUBJECT TEXT.
function notificationJob(
    vec<string> $args,
): \Illuminate\Notifications\SendQueuedNotifications {
    $notification =
        new QueuedTextNotification(vec[$args[0]], $args[2], $args[3]);
    $notification->id = \Illuminate\Support\Str::uuid();
    return new \Illuminate\Notifications\SendQueuedNotifications(
        (new \Illuminate\Notifications\AnonymousNotifiable())
            ->route($args[0], $args[1]),
        $notification,
        vec[$args[0]],
    );
}
