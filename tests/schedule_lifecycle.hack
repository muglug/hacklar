namespace Hacklar\Test;

use namespace HH\Lib\{C, IO, Str, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Events\{
    ScheduledTaskFailed,
    ScheduledTaskFinished,
    ScheduledTaskSkipped,
    ScheduledTaskStarting,
    SchedulePaused,
    ScheduleResumed,
};
use type Illuminate\Console\Scheduling\{
    CacheEventMutex,
    Schedule,
    SchedulePauseCommand,
    ScheduleResumeCommand,
};

// The scheduler's events, hooks, failures and pause signal over the
// database cache, on SQLite or MySQL. Uses schedule_services and
// run_schedule from tests/schedule.hack.
<<__EntryPoint>>
async function schedule_lifecycle_tests(): Awaitable<void> {
    $db = await \App\connect(null, ':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        await lifecycle_contract($db);
        await paused_schedule($db);
    } finally {
        await $db->close();
    }
}

function lifecycle_journal(
    Schedule $schedule,
    Ref<vec<string>> $journal,
): void {
    $schedule->eventDispatcher()->listen(async $event ==> {
        if ($event is ScheduledTaskStarting) {
            $journal->value[] =
                $event->task->getSummaryForDisplay().':starting';
        } else if ($event is ScheduledTaskFinished) {
            $journal->value[] =
                $event->task->getSummaryForDisplay().':finished';
        } else if ($event is ScheduledTaskFailed) {
            $journal->value[] = $event->task->getSummaryForDisplay().
                ':failed:'.
                $event->exception->getMessage();
        } else if ($event is ScheduledTaskSkipped) {
            $journal->value[] = $event->task->getSummaryForDisplay().
                ':skipped:'.
                (string)$event->reason;
        } else if ($event is SchedulePaused) {
            $journal->value[] = 'paused';
        } else if ($event is ScheduleResumed) {
            $journal->value[] = 'resumed';
        }
    });
}

async function lifecycle_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $now = 1704725100;
    $clock = new Hacklar\Clock('UTC', $now);
    $jobs = new Hacklar\JobQueue($db);
    $receipt = new Ref(vec[]);
    $jobs->register('scheduled.fixture', async $payload ==> {
        $receipt->value[] = $payload;
    });
    $console = new Artisan();
    $console->command('fixture', 0, 0, async $_ ==> {});
    $services = schedule_services($db, $clock, $console, $jobs);
    $processes = new \Illuminate\Process\Factory();
    $processes->fake(dict['*' => $processes->result('stdout', 'stderr', 7)]);
    $services->instance<\Illuminate\Process\Factory>($processes);
    $schedule = new Schedule(null, $services);
    $journal = new Ref(vec[]);
    lifecycle_journal($schedule, $journal);
    $slow = new Ref(vec[]);
    $schedule->whenTaskRunsLongerThan(-1, async ($task, $runtime) ==> {
        invariant($runtime >= 0.0, 'Runtimes are measured');
        $slow->value[] = $task->getSummaryForDisplay();
    });

    $schedule->call(async () ==> {
        $journal->value[] = 'body';
    })
        ->name('ok')
        ->before(async $_ ==> {
            $journal->value[] = 'before';
        })
        ->after(async $event ==> {
            invariant($event->exitCode === 0, 'After sees the exit code');
            $journal->value[] = 'after';
        })
        ->onSuccess(async $_ ==> {
            $journal->value[] = 'on_success';
        })
        ->onFailure(async $_ ==> {
            $journal->value[] = 'wrong-failure-hook';
        });
    $before = $schedule->call(async () ==> {
        $journal->value[] = 'wrong-before-body';
    })
        ->name('before-fails')
        ->withoutOverlapping()
        ->before(async $_ ==> {
            throw new \LogicException('before failed');
        })
        ->after(async $_ ==> {
            $journal->value[] = 'wrong-after-hook';
        });
    $schedule->call(async () ==> {
        throw new \RuntimeException('body failed');
    })
        ->name('throws')
        ->onFailure(async $event ==> {
            $journal->value[] = 'on_failure:'.(string)$event->exitCode;
        });
    $schedule->call(async () ==> {
        $journal->value[] = 'wrong-when-body';
    })
        ->name('when')
        ->when(false);
    $schedule->call(async () ==> {
        $journal->value[] = 'wrong-skip-body';
    })
        ->name('skip')
        ->skip(async $event ==> $event->description === 'skip');
    $schedule->call(async () ==> {
        $journal->value[] = 'wrong-cron-body';
    })
        ->name('not-due')
        ->daily()
        ->when(async $_ ==> {
            throw new \RuntimeException('a filter of an event not due ran');
        });
    $overlap = $schedule->call(async () ==> {
        $journal->value[] = 'wrong-overlap-body';
    })
        ->name('overlap')
        ->withoutOverlapping();
    $failing = $schedule->command('fixture', dict[0 => 'unexpected']);
    $schedule->exec('fixture-program');
    $schedule->job(new Hacklar\QueuedCommand(shape(
        'name' => 'scheduled.fixture',
        'payload' => 'once',
    )))
        ->onOneServer();
    $schedule->call(async () ==> {
        $journal->value[] = 'tail';
    })
        ->name('tail');

    $mutex = new CacheEventMutex(
        $services->make<\Illuminate\Contracts\Cache\Factory>(),
    );
    invariant(
        await $mutex->create($overlap),
        'Fixture holds the overlap mutex',
    );
    $output = await run_schedule($schedule, $services);
    $command = $failing->getSummaryForDisplay();
    $failure = 'Scheduled command ['.
        ($failing->command ?? '').
        '] failed with exit code [2].';
    $program = "fixture-program > '/dev/null' 2>&1";
    invariant(
        $journal->value ===
            vec[
                'ok:starting',
                'before',
                'body',
                'after',
                'on_success',
                'ok:finished',
                'before-fails:starting',
                'before-fails:failed:before failed',
                'throws:starting',
                'on_failure:1',
                'throws:failed:body failed',
                'when:skipped:condition_not_met',
                'skip:skipped:condition_not_met',
                'overlap:skipped:condition_not_met',
                $command.':starting',
                $command.':finished',
                $command.':failed:'.$failure,
                $program.':starting',
                $program.':finished',
                $program.
                ':failed:Scheduled command [fixture-program] failed with exit code [7].',
                'scheduled.fixture:starting',
                'scheduled.fixture:finished',
                'tail:starting',
                'tail',
                'tail:finished',
            ],
        'Lifecycle events, hooks and failures keep registration order: %s',
        (string)\json_encode($journal->value),
    );
    invariant(
        $slow->value ===
            vec[
                'ok',
                'before-fails',
                'throws',
                $command,
                $command,
                $program,
                $program,
                'scheduled.fixture',
                'tail',
            ],
        'Runtime handlers see finished and failed tasks: %s',
        (string)\json_encode($slow->value),
    );
    invariant(
        Str\contains($output, 'Running [ok]') &&
            Str\contains($output, 'Running [throws]') &&
            Str\contains($output, 'Running [fixture-program]'),
        'Each task is reported: %s',
        $output,
    );
    invariant(
        !await $mutex->exists($before),
        'A failing before callback releases the overlap mutex',
    );
    await $mutex->forget($overlap);
    invariant(await $jobs->workOne(), 'The scheduled job entered the queue');
    invariant(
        !await $jobs->workOne() && $receipt->value === vec['once'],
        'The scheduled job entered the queue once',
    );
}

async function paused_schedule(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', 1704725100 + 3600);
    $services = schedule_services($db, $clock, new Artisan());
    $schedule = new Schedule(null, $services);
    $journal = new Ref(vec[]);
    lifecycle_journal($schedule, $journal);
    $schedule->call(async () ==> {
        $journal->value[] = 'wrong-paused-body';
    })
        ->name('held');
    $schedule->call(async () ==> {
        $journal->value[] = 'body';
    })
        ->name('always')
        ->evenWhenPaused();
    $cache = $services->make<\Illuminate\Cache\Repository>();
    $io = \Illuminate\Console\OutputStyle::scripted(
        new IO\MemoryHandle(),
        new IO\MemoryHandle(),
        new IO\MemoryHandle(),
        false,
    );
    $pause = new SchedulePauseCommand($cache, $schedule->eventDispatcher());
    $pause->setOutput($io);
    await $pause->handle();
    await run_schedule($schedule, $services);
    $resume = new ScheduleResumeCommand($cache, $schedule->eventDispatcher());
    $resume->setOutput($io);
    await $resume->handle();
    $clock->advance(60);
    $journal->value[] = 'next minute';
    $schedule->call(async () ==> {})->name('later')->everyFiveMinutes();
    await run_schedule($schedule, $services);
    invariant(
        $journal->value ===
            vec[
                'paused',
                'held:skipped:paused',
                'always:starting',
                'body',
                'always:finished',
                'resumed',
                'next minute',
                'held:starting',
                'wrong-paused-body',
                'held:finished',
                'always:starting',
                'body',
                'always:finished',
            ],
        'A paused schedule runs only events marked evenWhenPaused: %s',
        (string)\json_encode($journal->value),
    );
    invariant(
        C\count(Vec\filter(
            $schedule->events(),
            $event ==> $event->description === 'later',
        )) ===
            1,
        'Events not due are left out',
    );
}
