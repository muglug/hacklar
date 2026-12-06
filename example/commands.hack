namespace App;

use namespace HH\Lib\{C, SecureRandom, Str};
use namespace Lara;

function awsClient(
    string $endpoint,
    string $region,
    string $service,
    int $timeout,
): Lara\CurlClient {
    return new Lara\CurlClient(
        awsCredentials($endpoint, $region, $service),
        $timeout,
    );
}

function awsCredentials(
    string $endpoint,
    string $region,
    string $service,
): Lara\AwsSigning {
    return shape(
        'origin' => $endpoint,
        'region' => $region,
        'service' => $service,
        'credentials' => Lara\AwsCredentialChain::configured(),
    );
}

function awsRegion(): string {
    return Lara\AwsCredentialChain::region(\Illuminate\Support\Env::get<>);
}

function maintenance(): Lara\Maintenance {
    return new Lara\Maintenance(setting('MAINTENANCE_DIRECTORY', __DIR__));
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
            'host' => Lara\OptionType::VALUE,
            'port' => Lara\OptionType::VALUE,
            'path' => Lara\OptionType::VALUE,
            'debug' => Lara\OptionType::FLAG,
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
            throw new Lara\CommandFailed(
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
        throw new Lara\CommandUsageError('Expected a JSON list in --members');
    return $decoded;
}

function announcementGroupEntries(
    vec<string> $messages,
    ?string $encoded,
): vec<Lara\GroupEntry> {
    $entries = \HH\Lib\Vec\map(
        $messages,
        $message ==> shape('name' => 'announce', 'payload' => $message),
    );
    foreach (
        $encoded is null ? vec[] : announcementMembersJson($encoded) as $member
    ) {
        if (!($member is dict<_, _>))
            throw new Lara\CommandUsageError('Each member must be an object');
        $message = $member['message'] ?? null;
        $queue = $member['queue'] ?? null;
        $connection = $member['connection'] ?? null;
        if (
            !($message is string) ||
            ($queue is nonnull && !($queue is string)) ||
            ($connection is nonnull && !($connection is string))
        )
            throw new Lara\CommandUsageError(
                'Expected a message and optional queue and connection names',
            );
        $entry = shape('name' => 'announce', 'payload' => $message);
        if ($queue is nonnull) $entry['queue'] = $queue;
        if ($connection is nonnull) $entry['connection'] = $connection;
        $entries[] = $entry;
    }
    if (C\is_empty($entries) || C\count($entries) > 100)
        throw new Lara\CommandUsageError(
            'Expected between 1 and 100 group members',
        );
    return $entries;
}

function commands(
    \Illuminate\Database\Connection $db,
    ?WorkflowStoreSelection $workflow = null,
): \Illuminate\Console\Application {
    $log = logger();
    $queueRegistry = $workflow['connections'] ?? queueConnections();
    $defaultJobs = () ==>
        jobs($db, null, null, false, $queueRegistry, null, null, $workflow);
    $services = new \Illuminate\Container\Container();
    $services->instance<\Illuminate\Database\Connection>($db);
    $services->instance<\Illuminate\Log\Logger>($log);
    $ticks = new Lara\Ticks($services, $log);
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
                invariant($result['code'] === 0, '%s', $result['stderr']);
                await $io->out($result['stdout']);
            },
        );
    $console->options(
        'storage:url KEY TTL_SECONDS [GET|PUT] [--disk=DISK]',
        2,
        3,
        dict['disk' => Lara\OptionType::VALUE],
        async $input ==> {
            $args = $input->arguments;
            $method = $args[2] ?? 'GET';
            $ttl = Lara\Value::integer($args[1]);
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
        $routes = Lara\RouteRows::fromRoutes(application($db)->routes());
        await $io->out((\json_encode($routes) as string)."\n");
    });
    $console->interactive('key:generate', 0, 0, async ($_, $io) ==> {
        await $io->out(
            'base64:'.
            \base64_encode(\Illuminate\Encryption\Encrypter::generateKey(
                \Lara\EncryptionConfig::configuredCipher(),
            )).
            "\n",
        );
    });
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
                'from' => Lara\OptionType::VALUE,
                'to' => Lara\OptionType::VALUE,
            ],
            async $input ==> {
                $name = $input->option('from') ??
                    setting('FILESYSTEM_DISK', 'local');
                $target = $input->option('to') ?? $name;
                $from = disk($name);
                $to = $target === $name ? $from : disk($target);
                await Lara\FileTransfer::copy(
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
            'recursive' => Lara\OptionType::FLAG,
            'directories' => Lara\OptionType::FLAG,
            'disk' => Lara\OptionType::VALUE,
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
    $schedule = new Lara\SchedulePlan();
    $schedule->every(
        'hourly-announcement',
        3600,
        'announce',
        'Hourly update',
        null,
        false,
        true,
    );
    $packages->schedule($schedule);
    $console->interactive('schedule:list', 0, 0, async ($_, $io) ==> {
        await $io->out((\json_encode($schedule->listing()) as string)."\n");
    });
    $clock = new Lara\Clock(setting('APP_TIMEZONE', 'UTC'));
    $runner =
        new Lara\ScheduleRunner($clock, new \Illuminate\Cache\Repository($db));
    $concurrent = \Illuminate\Support\Env::flag('SCHEDULE_CONCURRENT', false);
    $tick = async (
        \Illuminate\Console\OutputStyle $io,
        int $now,
        bool $repeating,
    ) ==> {
        if (maintenance()->response() is nonnull) return null;
        $report = await $schedule->tickReport(
            $db,
            $defaultJobs(),
            $now,
            $repeating,
            $concurrent,
        );
        foreach ($report->failures as $failure) {
            $log->log(Lara\LogLevel::ERROR, 'Scheduled task failed', dict[
                'task' => $failure->name,
                'stage' => $failure->stage,
                'exception' => \get_class($failure->error),
            ]);
            await $io->error(
                $failure->name.' failed. '.$failure->error->getMessage(),
            );
        }
        if (!C\is_empty($report->ran)) await $io->line('Enqueued');
        else if (!$repeating && C\is_empty($report->failures))
            await $io->line('Already scheduled');
        return $report;
    };
    $console->interactive('schedule:run', 0, 0, async ($_, $io) ==> {
        $failed = new \HH\Lib\Ref(false);
        await $runner->runMinute(
            $schedule->hasSubMinuteTasks(),
            async ($now, $repeating) ==> {
                $report = await $tick($io, $now, $repeating);
                if ($report is null) return false;
                if (!C\is_empty($report->failures)) $failed->value = true;
                return $report->hasDueSubMinute;
            },
        );
        if ($failed->value)
            throw new Lara\CommandFailed('Scheduled tasks failed');
    });
    $console->command('schedule:interrupt', 0, 0, $_ ==> $runner->interrupt());
    $console->interactive('schedule:work [--once]', 0, 1, async (
        $args,
        $io,
    ) ==> {
        $once = ($args[0] ?? '') === '--once';
        invariant(C\is_empty($args) || $once, 'Expected --once');
        $started = await $runner->signal();
        do {
            $report = await $tick($io, $clock->timestamp(), false);
            if ($once) {
                if ($report is nonnull && !C\is_empty($report->failures))
                    throw new Lara\CommandFailed('Scheduled tasks failed');
                return;
            }
            await \HH\Asio\usleep(1000000);
            $interrupted = await $runner->interruptedSince($started);
        } while (!$interrupted);
    });
    $queueOptions = dict[
        'queue' => Lara\OptionType::VALUE,
        'connection' => Lara\OptionType::VALUE,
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
    );
    $filter = (?string $text) ==> {
        if ($text is null) return dict[];
        $pair = Str\split($text, '=', 2);
        if (C\count($pair) !== 2 || $pair[0] === '')
            throw new Lara\CommandUsageError('Expected --attribute=name=value');
        return dict[$pair[0] => $pair[1]];
    };
    $console->options(
        'workflow:start MESSAGE [IDEMPOTENCY_KEY] [--unique=KEY] [--attribute=NAME=VALUE] [--purge-when-finished] [--queue=NAME] [--connection=DRIVER]',
        1,
        2,
        \HH\Lib\Dict\merge($queueOptions, dict[
            'attribute' => Lara\OptionType::VALUE,
            'purge-when-finished' => Lara\OptionType::FLAG,
            'unique' => Lara\OptionType::VALUE,
        ]),
        async $input ==> {
            $once = $input->arguments[1] ?? null;
            $unique = $input->option('unique');
            if ($once is nonnull && $unique is nonnull)
                throw new Lara\CommandUsageError(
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
            $ttl = Lara\Value::integer($args[1]);
            if ($ttl <= 0 || $ttl > 31536000)
                throw new Lara\CommandUsageError('Invalid URL lifetime');
            $owner = await $defaultJobs()->workflowTokenOwner($args[0]);
            if ($owner is null)
                throw new Lara\CommandUsageError(
                    'No active workflow owns the token',
                );
            await $io->line(Lara\WorkflowWebhook::url(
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
            $ttl = Lara\Value::integer($args[2]);
            invariant($ttl > 0 && $ttl <= 31536000, 'Invalid URL lifetime');
            $owner = await $defaultJobs()->workflowTokenOwner($args[0]);
            if ($owner is null)
                throw new Lara\CommandUsageError(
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
            'attribute' => Lara\OptionType::VALUE,
            'status' => Lara\OptionType::VALUE,
            'name' => Lara\OptionType::VALUE,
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
            'limit' => Lara\OptionType::VALUE,
            'grace' => Lara\OptionType::VALUE,
        ]),
        async $input ==> {
            $limit = $input->integer('limit', 100, 1, 1000);
            $grace = $input->integer('grace', 120, 60, 86400);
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
                throw new Lara\CommandUsageError(
                    'No retryable workflow on this queue',
                );
        },
    );
    $console->options(
        'workflow:prune [--hours=N]',
        0,
        0,
        dict['hours' => Lara\OptionType::VALUE],
        async $input ==> {
            $age = $input->integer('hours', 24, 0, 2147483647);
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
        dict['reason' => Lara\OptionType::VALUE],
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
            $ttl = Lara\Value::integer($args[2]);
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
            await broadcaster()->broadcast(
                vec[$args[0]],
                $args[1],
                $data,
                $args[3] ?? null,
            );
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
                throw new Lara\CommandUsageError(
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
    $groupEntryOptions = \HH\Lib\Dict\merge(
        $queueOptions,
        dict['members' => Lara\OptionType::VALUE],
    );
    $console->options(
        'queue:group MODE [MESSAGE...] [--members=JSON] [--allow-failures] [--queue=NAME] [--connection=DRIVER]',
        1,
        101,
        \HH\Lib\Dict\merge(
            $groupEntryOptions,
            dict['allow-failures' => Lara\OptionType::FLAG],
        ),
        async $input ==> {
            $entries = announcementGroupEntries(
                \HH\Lib\Vec\drop($input->arguments, 1),
                $input->option('members'),
            );
            $group = await $selectedQueue($input)->groups()->dispatch(
                Lara\JobGroupMode::assert($input->arguments[0]),
                $entries,
                null,
                null,
                shape('allow_failures' => $input->flag('allow-failures')),
            );
            await $input->io->line($group);
        },
    );
    $console->options(
        'queue:append ID [MESSAGE...] [--members=JSON] [--queue=NAME] [--connection=DRIVER]',
        1,
        101,
        $groupEntryOptions,
        async $input ==> {
            $args = $input->arguments;
            await $selectedQueue($input)->groups()->append(
                $args[0],
                announcementGroupEntries(
                    \HH\Lib\Vec\drop($args, 1),
                    $input->option('members'),
                ),
            );
        },
    );
    $console->options(
        'queue:prune-batches [--hours=N]',
        0,
        0,
        dict['hours' => Lara\OptionType::VALUE],
        async $input ==> {
            $hours = $input->integer('hours', 24, 0, 2147483647);
            await $input->io->out(
                (string)(
                    await $defaultJobs()->groups()
                        ->prune(\time() - $hours * 3600)
                ).
                "\n",
            );
        },
    );
    $console->interactive('queue:progress ID', 1, 1, async ($args, $io) ==> {
        await $io->out(
            (
                \json_encode(await $defaultJobs()->groups()->progress($args[0]))
                    as string
            ).
            "\n",
        );
    });
    $console->interactive('queue:children ID', 1, 1, async ($args, $io) ==> {
        await $io->line(
            \json_encode(await $defaultJobs()->groups()->children($args[0]))
                as string,
        );
    });
    $console->command('queue:cancel ID', 1, 1, async $args ==> {
        invariant(
            await $defaultJobs()->groups()->cancel($args[0]),
            'No active group with that ID',
        );
    });
    $console->options(
        'queue:retry-batch ID [--queue=NAME] [--connection=DRIVER]',
        1,
        1,
        $queueOptions,
        async $input ==> {
            $count = await $selectedQueue($input)->groups()
                ->retryFailed($input->arguments[0]);
            if ($count === 0)
                throw new Lara\CommandUsageError(
                    'No failed members in a retryable batch on this queue',
                );
            await $input->io->line((string)$count);
        },
    );
    $controls = new Lara\FeatureFlags($db);
    $scope = (string $connection, string $name) ==> $connection.':'.$name;
    $operatingScope = (\Illuminate\Console\CommandInput $input) ==> {
        $name = $input->option('queue');
        $connection = $input->option('connection');
        if ($name is null && $connection is null) return null;
        list($resolved, $lane) = $queueRegistry->select($connection, $name);
        return $scope($resolved, $lane);
    };
    $console->options(
        'queue:pause [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        $input ==> $controls->set(
            'system.queue.paused',
            true,
            $operatingScope($input),
        ),
    );
    $console->options(
        'queue:resume [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        $queueOptions,
        $input ==>
            $controls->forget('system.queue.paused', $operatingScope($input)),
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
        'queue:work [--once] [--stop-when-empty] [--max-jobs=N] [--concurrency=N] [--max-time=SECONDS] [--sleep=SECONDS] [--queue=NAME,...] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge($queueOptions, dict[
            'once' => Lara\OptionType::FLAG,
            'stop-when-empty' => Lara\OptionType::FLAG,
            'max-jobs' => Lara\OptionType::VALUE,
            'concurrency' => Lara\OptionType::VALUE,
            'max-time' => Lara\OptionType::VALUE,
            'sleep' => Lara\OptionType::VALUE,
        ]),
        async $input ==> {
            $once = $input->flag('once');
            $drain = $input->flag('stop-when-empty');
            $limit = $input->integer('max-jobs', 0, 1, \PHP_INT_MAX);
            $width = $input->integer('concurrency', 1, 1, 256);
            $duration = $input->integer('max-time', 0, 1, 2147483647);
            $sleep = $input->integer('sleep', -1, 0, 86400);
            $sleepMillis = $sleep < 0 ? 500 : $sleep * 1000;
            $deadline = (float)\microtime(true) + $duration;
            $sequence = $input->option('queue');
            list($connection, $defaultQueue) =
                $queueRegistry->select($input->option('connection'));
            $names = $sequence is null
                ? vec[$defaultQueue]
                : vec(keyset(Str\split($sequence, ',')));
            $shortPoll = C\count($names) > 1;
            $queues = dict[];
            foreach ($names as $name)
                $queues[$scope($connection, $name)] = jobs(
                    $db,
                    $name,
                    $connection,
                    $shortPoll,
                    $queueRegistry,
                    $workflowEvents,
                    null,
                    $workflow,
                );
            $restarts =
                \HH\Lib\Vec\concat(vec[null], \HH\Lib\Vec\keys($queues));
            $generations = () ==> \HH\Lib\Vec\map_async(
                $restarts,
                $queueScope ==>
                    $controls->value('system.queue.restart', $queueScope),
            );
            await $ticks->run(
                Lara\TickHost::worker($connection, $names),
                async $worker ==> {
                    $started = await $generations();
                    $count = 0;
                    while ($worker->running()) {
                        $ran = 0;
                        $paused =
                            await $controls->enabled('system.queue.paused');
                        if (!$paused && maintenance()->response() is null) {
                            $ready = vec[];
                            foreach ($queues as $name => $queue)
                                if (
                                    !await $controls->enabled(
                                        'system.queue.paused',
                                        $name,
                                    )
                                )
                                    $ready[] = $queue;
                            $slots = $once
                                ? 1
                                : (
                                    $limit > 0
                                        ? \HH\Lib\Math\minva(
                                            $width,
                                            $limit - $count,
                                        )
                                        : $width
                                );
                            $tasks = dict[];
                            for ($i = 0; $i < $slots; $i++)
                                $tasks[$i] = async () ==> {
                                    try {
                                        foreach ($ready as $queue) {
                                            if (!$worker->running())
                                                return false;
                                            if (await $queue->workOne())
                                                return true;
                                        }
                                        return false;
                                    } catch (\Exception $error) {
                                        if ($once || $drain) throw $error;
                                        \error_log($error->getMessage());
                                        return false;
                                    }
                                };
                            $results = await Lara\Tasks::run($tasks, $slots);
                            foreach ($results as $processed)
                                if ($processed) $ran++;
                        }
                        $count += $ran;
                        if (
                            $once ||
                            ($drain && $ran === 0) ||
                            ($limit > 0 && $count >= $limit)
                        )
                            return;
                        $remaining = $duration === 0
                            ? $sleepMillis
                            : (int)(
                                1000 * ($deadline - (float)\microtime(true))
                            );
                        if ($duration > 0 && $remaining <= 0) return;
                        if ($ran === 0)
                            await $worker->pause(
                                \HH\Lib\Math\minva($remaining, $sleepMillis),
                            );
                        if (
                            $duration > 0 &&
                            (float)\microtime(true) >= $deadline
                        ) return;
                        if ((await $generations()) !== $started) return;
                    }
                },
            );
        },
    );
    $console->interactive('queue:prune-payloads', 0, 0, async ($_, $io) ==> {
        $result = await $db->execute(
            Lara\Sql::raw('DELETE FROM lara_sqs_payloads WHERE expires <= ')
                ->then(Lara\Sql::value(\time())),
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
            await $input->io
                ->line(
                    \json_encode(await $selectedQueue($input)->failed())
                        as string,
                );
        },
    );
    $console->options(
        'queue:forget ID [--queue=NAME] [--connection=DRIVER]',
        1,
        1,
        $queueOptions,
        async $input ==> {
            invariant(
                await $selectedQueue($input)->forgetFailed(
                    $input->arguments[0],
                    \time(),
                ) ===
                    1,
                'No failed job with that ID',
            );
        },
    );
    $console->options(
        'queue:flush [--hours=N] [--queue=NAME] [--connection=DRIVER]',
        0,
        0,
        \HH\Lib\Dict\merge(
            $queueOptions,
            dict['hours' => Lara\OptionType::VALUE],
        ),
        async $input ==> {
            $age = $input->integer('hours', 0, 0, 2147483647);
            await $input->io->line((string)(
                await $selectedQueue($input)->forgetFailed(
                    null,
                    \time() - $age * 3600,
                )
            ));
        },
    );
    $console->options(
        'queue:retry ID [--queue=NAME] [--connection=DRIVER]',
        1,
        1,
        $queueOptions,
        async $input ==> {
            $id = $input->arguments[0];
            $queue = $selectedQueue($input);
            if ($id === 'all') {
                foreach (await $queue->failed() as $row)
                    await $queue->retry(($row['id'] ?? null) as string);
                return;
            }
            if (!await $queue->retry($id))
                throw
                    new \InvalidArgumentException('No failed job with that ID');
        },
    );
    $console->command(
        'notify CHANNEL RECIPIENT SUBJECT TEXT',
        4,
        4,
        async $args ==> {
            await notifications()->send(shape(
                'channel' => $args[0],
                'to' => $args[1],
                'subject' => $args[2],
                'text' => $args[3],
            ));
        },
    );
    $console->interactive(
        'notify:queue CHANNEL RECIPIENT SUBJECT TEXT',
        4,
        4,
        async ($args, $io) ==> {
            await $io->out(
                (
                    await notifications()->enqueue(
                        $defaultJobs(),
                        $db,
                        shape(
                            'channel' => $args[0],
                            'to' => $args[1],
                            'subject' => $args[2],
                            'text' => $args[3],
                        ),
                        \time(),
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
        await (new Lara\FeatureFlags($db))->set(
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
                    await (new Lara\FeatureFlags($db))->value(
                        $args[0],
                        $args[1] ?? null,
                    ),
                ) as string
            ).
            "\n",
        );
    });
    $console->command('feature:forget NAME [SCOPE]', 1, 2, async $args ==> {
        await (new Lara\FeatureFlags($db))->forget($args[0], $args[1] ?? null);
    });
    $console->interactive('feature:get NAME [SCOPE]', 1, 2, async (
        $args,
        $io,
    ) ==> {
        await $io->out(
            await (new Lara\FeatureFlags($db))->enabled(
                $args[0],
                $args[1] ?? null,
            )
                ? "on\n"
                : "off\n",
        );
    });
    $console->interactive('rate-limit:prune', 0, 0, async ($_, $io) ==> {
        $removed = await (new \Lara\RateLimiter($db))->prune();
        await $io->line((string)$removed);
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
                'lara_session_data',
            ] as $table
        ) {
            await $db->execute(
                Lara\Sql::raw('DELETE FROM ')
                    ->then(Lara\Sql::identifier($table))
                    ->then(Lara\Sql::raw(' WHERE expires <= '))
                    ->then(Lara\Sql::value(\time())),
            );
        }
    });
    $console->command('db:seed [NAME]', 0, 1, async $args ==> {
        $seeders = \HH\Lib\Dict\merge(
            dict['users' => seedUsers<>],
            packages()->seeders(),
        );
        $name = $args[0] ?? null;
        if ($name is nonnull && !C\contains_key($seeders, $name))
            throw new \InvalidArgumentException('Unknown seeder '.$name);
        await $db->transaction(
            async $tx ==> {
                foreach ($seeders as $key => $run) {
                    if ($name is null || $name === $key) await $run($tx);
                }
            },
            1,
            $db->dialect() === Lara\Dialect::SQLITE,
        );
    });
    $console->interactive('migrate:status', 0, 0, async ($_, $io) ==> {
        foreach (
            await \Illuminate\Database\Migrations\Migrator::status(
                $db,
                migrations($db->dialect()),
            ) as $id => $applied
        )
            await $io->out(($applied ? 'Applied ' : 'Pending ').$id."\n");
        $store = $workflow['database'] ?? null;
        if ($store is nonnull) {
            foreach (
                await \Illuminate\Database\Migrations\Migrator::status(
                    $store,
                    workflowMigrations($store->dialect()),
                ) as $id => $applied
            )
                await $io->line(
                    ($applied ? 'Workflow applied ' : 'Workflow pending ').$id,
                );
        }
    });
    $console->interactive('migrate', 0, 0, async ($_, $io) ==> {
        $ids = await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            migrations($db->dialect()),
        );
        await $io->out(
            C\is_empty($ids) ? "Already migrated\n" : Str\join($ids, "\n")."\n",
        );
        $store = $workflow['database'] ?? null;
        if ($store is nonnull) {
            $ids = await \Illuminate\Database\Migrations\Migrator::run(
                $store,
                workflowMigrations($store->dialect()),
            );
            if (C\is_empty($ids))
                await $io->line('Workflow store already migrated');
            else
                foreach ($ids as $id)
                    await $io->line('Workflow applied '.$id);
        }
    });
    return $console;
}
