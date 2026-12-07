namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Hacklar;
use type HH\Lib\Ref;

<<__EntryPoint>>
async function schedule_runner_tests(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $cache = new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\DatabaseStore($db, 'lara_cache'),
        );
        $jobs = new Hacklar\JobQueue($db);
        $clock = new Hacklar\Clock('UTC', 117);
        $called = new Ref(vec[]);
        $pauses = new Ref(0);
        $runner = new Hacklar\ScheduleRunner($clock, $cache, async $_ ==> {
            $pauses->value++;
            $clock->advance(1);
        });
        $plan = new Hacklar\SchedulePlan();
        $plan->call('second', 1, async () ==> {
            $called->value[] = 'second-'.(string)$clock->timestamp();
        });
        $plan->call('regular', 60, async () ==> {
            $called->value[] = 'regular-'.(string)$clock->timestamp();
        });

        await $runner->interrupt();
        await run_schedule_window($runner, $plan, $db, $jobs);
        invariant(
            $called->value ===
                vec['second-117', 'regular-117', 'second-118', 'second-119'] &&
                $pauses->value === 3,
            'Old signals are ignored and repeats stop at the minute boundary',
        );

        $clock->advance(57);
        $called->value = vec[];
        $interrupt = new Hacklar\ScheduleRunner($clock, $cache);
        $runner = new Hacklar\ScheduleRunner($clock, $cache, async $_ ==> {
            $clock->advance(1);
            await $interrupt->interrupt();
        });
        await run_schedule_window($runner, $plan, $db, $jobs);
        invariant(
            $called->value === vec['second-177', 'regular-177'],
            'A different runner can stop this minute before the next tick',
        );

        $clock->advance(59);
        $plan = new Hacklar\SchedulePlan();
        $plan->call(
            'ineligible',
            1,
            async () ==> {
                invariant_violation('An ineligible task cannot run');
            },
            shape('when' => $_ ==> false),
        );
        await run_schedule_window($runner, $plan, $db, $jobs);
        invariant(
            $clock->timestamp() === 237,
            'A registered but ineligible task does not keep a run open',
        );

        $plan = new Hacklar\SchedulePlan();
        $plan->call('slow', 1, async () ==> {
            $clock->advance(6);
        });
        await run_schedule_window($runner, $plan, $db, $jobs);
        invariant(
            $clock->timestamp() === 243,
            'A slow task may finish after the minute without starting another tick',
        );
    } finally {
        await $db->close();
    }
}

async function run_schedule_window(
    Hacklar\ScheduleRunner $runner,
    Hacklar\SchedulePlan $plan,
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    await $runner->runMinute(
        $plan->hasSubMinuteTasks(),
        async ($now, $repeating) ==> {
            $report = await $plan->tickReport($db, $jobs, $now, $repeating);
            invariant(
                C\is_empty($report->failures),
                'Unexpected schedule failure',
            );
            return $report->hasDueSubMinute;
        },
    );
}
