namespace Hacklar\Test;

use namespace HH\Lib\{C, File, IO, Str};
use namespace Hacklar;
use type HackCompat\Cron\CronExpression;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Scheduling\{
    CacheEventMutex,
    Schedule,
    ScheduleRunCommand,
};
use type Illuminate\Container\Container;

// The application the scheduler asks about maintenance and environment.
final class ScheduleFixtureApplication
    implements \Illuminate\Contracts\Foundation\Application {
    public bool $down = false;

    public function __construct(public string $name = 'production') {}

    public function environment(): string {
        return $this->name;
    }

    public async function isDownForMaintenance(): Awaitable<bool> {
        return $this->down;
    }
}

<<__EntryPoint>>
async function scheduled_jobs_test(): Awaitable<void> {
    $now = 1704725100; // Mon Jan 8 2024, 09:45 America/New_York
    $clock = new Hacklar\Clock('America/New_York', $now);
    invariant($clock->now()->format('H:i') === '09:45', 'Timezone projection');
    invariant(
        $clock->today()->format('Y-m-d H:i') === '2024-01-08 00:00',
        'Local midnight',
    );
    $clock->advance(15 * 60);
    invariant($clock->timestamp() === $now + 900, 'Frozen clock advances');
    invariant(
        $clock->parse('2024-02-29', 'Y-m-d')->format('m-d') === '02-29',
        'Parse leap day',
    );
    cron_expressions($now);
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await scheduled_jobs($db, $now);
        await foreground_tasks($db, $now);
    } finally {
        await $db->close();
    }
}

function cron_expressions(int $now): void {
    $at = (new \DateTimeImmutable('@'.(string)$now));
    $office = new CronExpression('*/15 9 * JAN MON-FRI');
    invariant(
        $office->isDue($at, 'America/New_York') &&
            !$office->isDue($at->modify('+1 minute'), 'America/New_York'),
        'Local timezone, weekday, month and step',
    );
    $days = new CronExpression('45 14 12 * 1');
    invariant(
        $days->isDue($at) && !$days->isDue($at->modify('+1 day')),
        'Either restricted day can match',
    );
    $daily = new CronExpression('@daily');
    invariant(
        $daily->getExpression() === '0 0 * * *' &&
            $daily->getNextRunDate($at)->format('Y-m-d H:i') ===
                '2024-01-09 00:00' &&
            $daily->getPreviousRunDate($at)->format('Y-m-d H:i') ===
                '2024-01-08 00:00',
        'Aliases expand and step to the next and previous runs',
    );
    $leap = new CronExpression('30 6 29 2 *');
    invariant(
        $leap->getNextRunDate($at, 1, false, 'UTC')->format('Y-m-d H:i e') ===
            '2028-02-29 06:30 UTC',
        'The nth run skips to later years',
    );
    $minute = new CronExpression('45 14 * * *');
    invariant(
        $minute->getNextRunDate($at, 0, true)->getTimestamp() === $now &&
            $minute->getNextRunDate($at)->getTimestamp() === $now + 86400,
        'The current minute counts only when allowed',
    );
    $invalid = false;
    try {
        new CronExpression('61 * * * *');
    } catch (\InvalidArgumentException $_) {
        $invalid = true;
    }
    invariant($invalid, 'Out-of-range fields are rejected');
}

function schedule_services(
    \Illuminate\Database\Connection $db,
    Hacklar\Clock $clock,
    Artisan $console,
    ?Hacklar\JobQueue $jobs = null,
): Container {
    $databases = new Container();
    $databases->instance<\Illuminate\Database\Connection>($db);
    $cache = new \Illuminate\Cache\CacheManager(
        $databases,
        shape(
            'default' => 'database',
            'stores' => dict[
                'database' => shape('driver' => 'database', 'table' => 'cache'),
            ],
        ),
        null,
        $clock,
    );
    $services = new Container();
    $services->instance<\Illuminate\Contracts\Cache\Factory>($cache);
    $services->instance<\Illuminate\Cache\Repository>($cache->store());
    $services->instance<Hacklar\Clock>($clock);
    $services->instance<Artisan>($console);
    if ($jobs is nonnull)
        $services->instance<\Illuminate\Contracts\Bus\Dispatcher>(
            new \Illuminate\Bus\Dispatcher(($_connection, $_queue) ==> $jobs),
        );
    return $services;
}

async function run_schedule(
    Schedule $schedule,
    Container $services,
    ?ScheduleFixtureApplication $app = null,
): Awaitable<string> {
    $console = new Artisan();
    (
        new ScheduleRunCommand(
            $schedule,
            $services->make<\Illuminate\Cache\Repository>(),
            $app ?? new ScheduleFixtureApplication(),
            $services,
            null,
            $services->make<Hacklar\Clock>(),
        )
    )->register($console);
    $output = new IO\MemoryHandle();
    $errors = new IO\MemoryHandle();
    $status = await $console->run(
        vec['schedule:run'],
        \Illuminate\Console\OutputStyle::scripted(
            new IO\MemoryHandle(),
            $output,
            $errors,
            false,
        ),
    );
    invariant($status === 0, 'schedule:run failed: %s', $errors->getBuffer());
    return $output->getBuffer();
}

async function scheduled_jobs(
    \Illuminate\Database\Connection $db,
    int $now,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', $now);
    $jobs = new Hacklar\JobQueue($db);
    $jobs->register('sample', async $_ ==> {});
    $services = schedule_services($db, $clock, new Artisan(), $jobs);
    $define = () ==> {
        $schedule = new Schedule(null, $services);
        $schedule->call(async () ==> {
            invariant_violation('A skipped callback cannot run');
        })
            ->name('skip')
            ->skip(true);
        $schedule->job(new Hacklar\QueuedCommand(shape(
            'name' => 'sample',
            'payload' => 'office',
        )))
            ->name('office')
            ->weekdays()
            ->everyFifteenMinutes()
            ->between('9:00', '17:00')
            ->timezone('America/New_York')
            ->onOneServer();
        return $schedule;
    };
    $first = await run_schedule($define(), $services);
    $queued = (await $jobs->status())['ready'];
    invariant(
        Str\contains($first, 'Running [office]') &&
            Str\contains($first, 'DONE') &&
            $queued === 1,
        'A due job entered the queue: %s',
        $first,
    );
    $second = await run_schedule($define(), $services);
    $ready = (await $jobs->status())['ready'];
    invariant(
        Str\contains(
            $second,
            'Skipping [office] because the command already ran on another server.',
        ) &&
            $ready === 1,
        'Another scheduler skips a claimed minute: %s',
        $second,
    );
    $clock->advance(60);
    $third = await run_schedule($define(), $services);
    invariant(
        Str\contains($third, 'No scheduled commands are ready to run.'),
        'A minute outside the expression runs nothing: %s',
        $third,
    );
    $clock->advance(14 * 60);
    $down = new ScheduleFixtureApplication();
    $down->down = true;
    invariant(
        Str\contains(
            await run_schedule($define(), $services, $down),
            'No scheduled commands are ready to run.',
        ),
        'Maintenance mode holds events back',
    );
    invariant(
        Str\contains(
            await run_schedule(
                $define(),
                $services,
                new ScheduleFixtureApplication('local'),
            ),
            'Running [office]',
        ),
        'Events without environments run in every environment',
    );
}

async function foreground_tasks(
    \Illuminate\Database\Connection $db,
    int $now,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', $now + 7200);
    $calls = new \HH\Lib\Ref('');
    $console = new Artisan();
    $console->command('collect VALUE', 1, 1, async $args ==> {
        $calls->value .= $args[0];
    });
    $services = schedule_services($db, $clock, $console);
    $output = \sys_get_temp_dir().'/schedule-test-'.\bin2hex(\random_bytes(4));
    $schedule = new Schedule(null, $services);
    $command = $schedule->command('collect', dict[0 => 'b'])
        ->before(async $_ ==> {
            $calls->value .= 'a';
        })
        ->after(async $event ==> {
            invariant($event->exitCode === 0, 'Command failed');
            $calls->value .= 'c';
        })
        ->withoutOverlapping();
    invariant(
        Str\ends_with($command->command ?? '', "'artisan.hack' collect 'b'"),
        'Commands are Artisan command lines: %s',
        $command->command ?? '',
    );
    $schedule->exec('printf', dict[0 => '%s', 1 => 'd'])
        ->sendOutputTo($output)
        ->thenWithOutput(async ($_, $text) ==> {
            $calls->value .= $text->toString();
        });
    $schedule->call(async () ==> {
        $calls->value .= 'e';
    })
        ->name('call');
    $schedule->call(async () ==> false)
        ->name('false')
        ->onFailure(async $event ==> {
            $calls->value .= 'f'.(string)$event->exitCode;
        });
    $first = await run_schedule($schedule, $services);
    invariant(
        $calls->value === 'abcdef1',
        'Foreground tasks run in order with hooks: %s',
        $calls->value,
    );
    invariant(
        Str\contains($first, 'Running [call]') &&
            Str\contains($first, "'artisan.hack' collect 'b'") &&
            Str\contains($first, 'FAIL'),
        'Each task reports its outcome: %s',
        $first,
    );
    $mutex = new CacheEventMutex(
        $services->make<\Illuminate\Contracts\Cache\Factory>(),
    );
    invariant(
        !await $mutex->exists($command),
        'The command released its overlap mutex',
    );
    invariant(await $mutex->create($command), 'Hold the overlap mutex');
    $calls->value = '';
    await run_schedule($schedule, $services);
    invariant(
        $calls->value === 'def1',
        'An overlapping command is skipped: %s',
        $calls->value,
    );
    await $mutex->forget($command);
    $file = File\open_read_only($output);
    using ($file->closeWhenDisposed()) {
        invariant(
            await $file->readAllAsync() === 'd',
            'Command output goes to its file',
        );
    }
    \unlink($output);
    invariant(
        C\count($schedule->events()) === 4,
        'Each definition is one event',
    );
}
