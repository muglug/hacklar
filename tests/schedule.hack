namespace Hacklar\Test;

use namespace Hacklar;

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
    $test =
        new Hacklar\CronExpression('*/15 9 * JAN MON-FRI', 'America/New_York');
    invariant(
        $test->matches($now) && !$test->matches($now + 60),
        'Local timezone, weekday, month and step',
    );
    $days = new Hacklar\CronExpression('45 14 12 * 1', 'UTC');
    invariant(
        $days->matches($now) && !$days->matches($now + 86400),
        'Either restricted day can match',
    );
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $jobs = new Hacklar\JobQueue($db);
        $jobs->register('sample', async $_ ==> {});
        $plan = new Hacklar\SchedulePlan();
        $plan->every('skip', 1, 'sample', '', $_ ==> false);
        $plan->cron(
            'office',
            '*/15 9 * * MON-FRI',
            'America/New_York',
            'sample',
            '',
            $t ==> $t > 0,
            false,
            true,
        );
        invariant(
            (await $plan->tick($db, $jobs, $now)) === vec['office'],
            'Calendar job entered queue',
        );
        invariant(
            (await $plan->tick($db, $jobs, $now + 1)) === vec[],
            'Minute already claimed',
        );
        invariant(
            (await $plan->tick($db, $jobs, $now + 60)) === vec[],
            'Minute outside expression',
        );
        $plan = new Hacklar\SchedulePlan();
        $calls = new \HH\Lib\Ref('');
        $console = new \Illuminate\Console\Application();
        $console->command('collect VALUE', 1, 1, async $args ==> {
            $calls->value .= $args[0];
        });
        $plan->command(
            'cmd',
            10,
            $console,
            vec['collect', 'b'],
            shape(
                'before' => async () ==> {
                    $calls->value .= 'a';
                },
                'after' => async $failure ==> {
                    invariant($failure is null, 'Command failed');
                    $calls->value .= 'c';
                },
                'overlap_ttl' => 60,
            ),
        );
        $plan->program(
            'exec',
            '* * * * *',
            (new \Illuminate\Process\Factory())->newPendingProcess(),
            vec['printf', '%s', 'd'],
            ($_, $out) ==> {
                $calls->value .= $out;
            },
            shape('timezone' => 'UTC'),
        );
        $plan->call('call', 10, async () ==> {
            $calls->value .= 'e';
        });
        invariant(
            await $plan->tick($db, $jobs, $now) ===
                vec['cmd', 'exec', 'call'] &&
                $calls->value === 'abcde',
            'Foreground tasks run in order with hooks',
        );
        $locked = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'schedule:cmd',
            60,
        );
        if (!await $locked->acquire()) $locked = null;
        invariant($locked is nonnull, 'Task released overlap lock');
        invariant(
            await $plan->tick($db, $jobs, $now + 10) === vec['exec', 'call'],
            'Overlapping execution skipped',
        );
        invariant(await $locked->release(), 'Release held lease');
    } finally {
        await $db->close();
    }
}
