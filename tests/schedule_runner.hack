namespace Hacklar\Test;

use namespace Hacklar;
use type HH\Lib\Ref;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Scheduling\{Schedule, ScheduleInterruptCommand};

// Sub-minute events in schedule:run, with a frozen clock that each faked
// 100ms sleep advances. Uses schedule_services and run_schedule from
// tests/schedule.hack.
<<__EntryPoint>>
async function schedule_runner_tests(): Awaitable<void> {
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $clock = new Hacklar\Clock('UTC', 117);
        \Illuminate\Support\Sleep::fake();
        \Illuminate\Support\Sleep::whenFakingSleep(async $microseconds ==> {
            $clock->advanceMicroseconds($microseconds);
        });
        $services = schedule_services($db, $clock, new Artisan());
        $cache = $services->make<\Illuminate\Cache\Repository>();
        $interrupt = new ScheduleInterruptCommand($cache, $clock);
        $called = new Ref(vec[]);
        $schedule = new Schedule(null, $services);
        $schedule->call(async () ==> {
            $called->value[] = 'second-'.(string)$clock->timestamp();
        })
            ->name('second')
            ->everySecond();
        $schedule->call(async () ==> {
            $called->value[] = 'regular-'.(string)$clock->timestamp();
        })
            ->name('regular');

        await store_interrupt($interrupt, $clock);
        $clock->advanceMicroseconds(1000);
        await run_schedule($schedule, $services);
        invariant(
            $called->value ===
                vec['second-117', 'regular-117', 'second-118', 'second-119'] &&
                $clock->timestamp() === 120,
            'Old signals are ignored and repeats stop at the minute boundary: %s',
            (string)\json_encode($called->value),
        );

        $clock->advance(57);
        $called->value = vec[];
        $schedule = new Schedule(null, $services);
        $schedule->call(async () ==> {
            $called->value[] = 'second-'.(string)$clock->timestamp();
            if ($clock->timestamp() === 178)
                await store_interrupt($interrupt, $clock);
        })
            ->name('second')
            ->everySecond();
        await run_schedule($schedule, $services);
        invariant(
            $called->value === vec['second-177', 'second-178'],
            'An interrupt stops this minute before the next repeat: %s',
            (string)\json_encode($called->value),
        );

        $clock->advance(239 - $clock->timestamp());
        $schedule = new Schedule(null, $services);
        $schedule->call(async () ==> {
            $clock->advance(6);
        })
            ->name('slow')
            ->everySecond();
        await run_schedule($schedule, $services);
        invariant(
            $clock->timestamp() === 245,
            'A slow task may finish after the minute without repeating',
        );

        $clock->advance(55);
        $calls = new Ref(0);
        $schedule = new Schedule(null, $services);
        $schedule->call(async () ==> {
            $calls->value++;
        })
            ->name('ineligible')
            ->everyFifteenSeconds()
            ->when(async $_ ==> $calls->value === 0);
        await run_schedule($schedule, $services);
        invariant(
            $calls->value === 1 && $clock->timestamp() === 360,
            'Filters are checked again before each repeat',
        );
    } finally {
        await $db->close();
    }
}

async function store_interrupt(
    ScheduleInterruptCommand $interrupt,
    Hacklar\Clock $clock,
): Awaitable<void> {
    $output = new \HH\Lib\IO\MemoryHandle();
    $interrupt->setOutput(\Illuminate\Console\OutputStyle::scripted(
        new \HH\Lib\IO\MemoryHandle(),
        $output,
        new \HH\Lib\IO\MemoryHandle(),
        false,
    ));
    await $interrupt->handle();
    invariant(
        $output->getBuffer() ===
            "   INFO  Broadcasting schedule interrupt signal.\n" &&
            $clock->isFrozen(),
        'Interrupt reports its signal',
    );
}
