namespace Hacklar\Test;

use namespace HH\Lib\{C, IO, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

<<__EntryPoint>>
async function schedule_lifecycle_tests(): Awaitable<void> {
    $db = await \App\connect(null, ':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        await lifecycle_contract($db);
        await legacy_schedule_tick($db);
        if ($db->dialect() === Hacklar\Dialect::SQLITE)
            await concurrent_schedule_tick($db);
    } finally {
        await $db->close();
    }
}

async function lifecycle_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $now = 1704725100;
    $events = new \Illuminate\Events\Dispatcher<Hacklar\ScheduleEvent>();
    $plan = new Hacklar\SchedulePlan($events);
    $jobs = new Hacklar\JobQueue($db);
    $journal = new Ref(vec[]);
    $receipt = new Ref(vec[]);
    $jobs->register('scheduled.fixture', async $payload ==> {
        $receipt->value[] = $payload;
    });
    $plan->events()->listen(async $event ==> {
        if (
            $event->name === 'lifecycle-listener' &&
            $event->kind === Hacklar\ScheduleEventKind::STARTING
        ) throw new \RuntimeException('observer failed');
    });
    $events->listen(async $event ==> {
        invariant(
            $event->description !== '',
            'Lifecycle includes task scheduling information',
        );
        $result = $event->result;
        if ($result is nonnull)
            invariant(
                $result->name === $event->name,
                'Event carries its task result',
            );
        // A lifecycle listener may reach the same DB that claimed a queued task.
        if ($event->name === 'lifecycle-dispatch')
            await $db->execute(Hacklar\Sql::raw('SELECT 1'));
        $journal->value[] = $event->name.
            ':'.
            (string)$event->kind.
            ($event->reason is null ? '' : ':'.(string)$event->reason);
    });

    $plan->call(
        'lifecycle-ok',
        10,
        async () ==> {
            $journal->value[] = 'body';
        },
        shape(
            'before' => async () ==> {
                $journal->value[] = 'before';
            },
            'after' => async $error ==> {
                invariant(
                    $error is null,
                    'Legacy after receives the successful outcome',
                );
                $journal->value[] = 'after';
            },
            'after_result' => async (Hacklar\ScheduleResult $result) ==> {
                invariant(
                    $result->succeeded() &&
                        $result->exitCode === 0 &&
                        $result->durationNs >= 0 &&
                        $result->description === 'every 10s' &&
                        $result->process is null,
                    'Typed after receives the callback outcome',
                );
                $journal->value[] = 'after_result';
            },
            'on_success' => async $_ ==> {
                $journal->value[] = 'on_success';
            },
            'on_failure' => async $_ ==> {
                $journal->value[] = 'wrong-success-hook';
            },
        ),
    );
    $primary = new \LogicException('before failed');
    $plan->call(
        'lifecycle-before',
        10,
        async () ==> {
            $journal->value[] = 'wrong-before-body';
        },
        shape(
            'overlap_ttl' => 60,
            'before' => async () ==> {
                throw $primary;
            },
            'after' => async (?\Throwable $error) ==> {
                invariant(
                    $error?->getMessage() === $primary->getMessage(),
                    'Legacy after sees the original failure',
                );
                $journal->value[] = 'after_before_failure';
                throw new \RuntimeException('legacy after failed too');
            },
            'on_failure' => async (Hacklar\ScheduleResult $result) ==> {
                invariant(
                    $result->error?->getMessage() === $primary->getMessage() &&
                        $result->exitCode is null,
                    'Failure hook sees the original error before post-run errors',
                );
                $journal->value[] = 'on_before_failure';
            },
        ),
    );
    $plan->call(
        'lifecycle-after',
        10,
        async () ==> {},
        shape(
            'after_result' => async (Hacklar\ScheduleResult $result) ==> {
                invariant(
                    $result->succeeded(),
                    'Body succeeds before the hook fails',
                );
                throw new \RuntimeException('typed after failed');
            },
            'on_success' => async (Hacklar\ScheduleResult $result) ==> {
                invariant(
                    $result->succeeded(),
                    'Success hook eligibility is unchanged',
                );
                $journal->value[] = 'on_success_after_hook';
            },
            'on_failure' => async $_ ==> {
                $journal->value[] = 'wrong-after-hook';
            },
        ),
    );
    $plan->call('lifecycle-listener', 10, async () ==> {
        $journal->value[] = 'body_after_listener_error';
    });
    $plan->call(
        'lifecycle-when',
        10,
        async () ==> {
            $journal->value[] = 'wrong-when-body';
        },
        shape('when' => $_ ==> false),
    );
    $plan->call(
        'lifecycle-skip',
        10,
        async () ==> {
            $journal->value[] = 'wrong-skip-body';
        },
        shape('skip' => $_ ==> true),
    );
    $plan->call(
        'lifecycle-check',
        10,
        async () ==> {
            $journal->value[] = 'wrong-check-body';
        },
        shape(
            'when' => $_ ==> {
                throw new \RuntimeException('predicate failed');
            },
        ),
    );
    $plan->call(
        'lifecycle-not-due',
        '0 0 * * *',
        async () ==> {
            $journal->value[] = 'wrong-cron-body';
        },
        shape(
            'when' => $_ ==> {
                throw new \RuntimeException('wrong-cron-predicate');
            },
        ),
    );
    $plan->call(
        'lifecycle-overlap',
        10,
        async () ==> {
            $journal->value[] = 'wrong-overlap-body';
        },
        shape('overlap_ttl' => 60),
    );
    $lock = new \Illuminate\Cache\DatabaseLock(
        $db,
        'cache_locks',
        'schedule:lifecycle-overlap',
        60,
    );
    if (!await $lock->acquire()) $lock = null;
    invariant($lock is nonnull, 'Fixture has an active overlap lock');
    $program = new \Illuminate\Process\Factory();
    $program->fake(dict['*' => $program->result('stdout', 'stderr', 7)]);
    $plan->program(
        'lifecycle-program',
        60,
        $program->newPendingProcess(),
        vec['fixture'],
    );
    $console = new \Illuminate\Console\Application(
        null,
        new \Illuminate\Console\OutputStyle(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        ),
    );
    $console->command('fixture VALUE', 1, 1, async $_ ==> {});
    $plan->command('lifecycle-command', 60, $console, vec['fixture']);
    $plan->every(
        'lifecycle-dispatch-failed',
        60,
        'scheduled.unknown',
        'retry',
        null,
        false,
        true,
    );
    $plan->every(
        'lifecycle-dispatch',
        60,
        'scheduled.fixture',
        'once',
        null,
        false,
        true,
    );
    $plan->call('lifecycle-tail', 60, async () ==> {
        $journal->value[] = 'tail';
    });

    try {
        $report = await $plan->tickReport($db, $jobs, $now);
        invariant(
            $plan->hasSubMinuteTasks() &&
                $report->hasDueSubMinute &&
                $report->ran ===
                    vec[
                        'lifecycle-ok',
                        'lifecycle-listener',
                        'lifecycle-dispatch',
                        'lifecycle-tail',
                    ],
            'Entries continue in registration order after failures',
        );
        invariant(
            Vec\map($report->failures, $failure ==> $failure->stage) ===
                vec[
                    'before',
                    'after',
                    'after_result',
                    'listener:starting',
                    'predicate',
                    'task',
                    'task',
                    'claim',
                ],
            'Failures identify the checks, hooks, listeners, and work that failed',
        );
        $results = dict[];
        foreach ($report->results as $result)
            $results[$result->name] = $result;
        $before = ($results['lifecycle-before'] ?? null) as nonnull;
        $after = ($results['lifecycle-after'] ?? null) as nonnull;
        $command = ($results['lifecycle-command'] ?? null) as nonnull;
        $process = ($results['lifecycle-program'] ?? null) as nonnull;
        $details = $process->process as nonnull;
        invariant(
            $before->error?->getMessage() === $primary->getMessage() &&
                !$after->succeeded() &&
                $after->exitCode === 0 &&
                !$command->succeeded() &&
                $command->exitCode === 2 &&
                !$process->succeeded() &&
                $process->exitCode === 7 &&
                $details->output() === "stdout\n" &&
                $details->errorOutput() === "stderr\n",
            'Results preserve primary error, exit status and program output',
        );
        invariant(
            $journal->value ===
                vec[
                    'lifecycle-ok:starting',
                    'before',
                    'body',
                    'after',
                    'after_result',
                    'on_success',
                    'lifecycle-ok:finished',
                    'lifecycle-before:starting',
                    'after_before_failure',
                    'on_before_failure',
                    'lifecycle-before:finished',
                    'lifecycle-before:failed',
                    'lifecycle-after:starting',
                    'on_success_after_hook',
                    'lifecycle-after:finished',
                    'lifecycle-after:failed',
                    'lifecycle-listener:starting',
                    'body_after_listener_error',
                    'lifecycle-listener:finished',
                    'lifecycle-when:skipped:predicate',
                    'lifecycle-skip:skipped:predicate',
                    'lifecycle-check:failed',
                    'lifecycle-overlap:skipped:overlap',
                    'lifecycle-program:starting',
                    'lifecycle-program:finished',
                    'lifecycle-program:failed',
                    'lifecycle-command:starting',
                    'lifecycle-command:finished',
                    'lifecycle-command:failed',
                    'lifecycle-dispatch-failed:failed',
                    'lifecycle-dispatch:starting',
                    'lifecycle-dispatch:finished',
                    'lifecycle-tail:starting',
                    'tail',
                    'lifecycle-tail:finished',
                ],
            'Lifecycle ordering distinguishes a skip, admission error and failed task',
        );
        $released = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'schedule:lifecycle-before',
            60,
        );
        if (!await $released->acquire()) $released = null;
        invariant($released is nonnull, 'Failures release the overlap lock');
        await $released->release();
        $jobs->register('scheduled.unknown', async $payload ==> {
            $receipt->value[] = $payload;
        });
        $journal->value = vec[];
        $retryPlan = new Hacklar\SchedulePlan();
        $retryPlan->every(
            'lifecycle-dispatch-failed',
            60,
            'scheduled.unknown',
            'retry',
            null,
            false,
            true,
        );
        $retryPlan->every(
            'lifecycle-dispatch',
            60,
            'scheduled.fixture',
            'once',
            null,
            false,
            true,
        );
        $retryPlan->events()->listen(async $event ==> {
            $journal->value[] = $event->name.
                ':'.
                (string)$event->kind.
                ($event->reason is null ? '' : ':'.(string)$event->reason);
        });
        $repeat = await $retryPlan->tickReport($db, $jobs, $now);
        invariant(
            $repeat->ran === vec['lifecycle-dispatch-failed'] &&
                C\contains(
                    $journal->value,
                    'lifecycle-dispatch:skipped:claimed',
                ),
            'Failed enqueue rolls back its slot and successful enqueue claims once',
        );
        for ($i = 0; $i < 2; $i++) {
            $worked = await $jobs->workOne();
            invariant($worked, 'Scheduled dispatch produced a queue job');
        }
        invariant(
            !await $jobs->workOne() &&
                Vec\sort($receipt->value) === vec['once', 'retry'],
            'Only the two committed schedule claims entered the queue',
        );
    } finally {
        await $lock->release();
    }
}

async function legacy_schedule_tick(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $plan = new Hacklar\SchedulePlan();
    $run = new Ref(false);
    $repeat = new Ref(false);
    $failure = new \LogicException('first legacy failure');
    $plan->call('legacy-error', 60, async () ==> {
        throw $failure;
    });
    $plan->call('legacy-other', 60, async () ==> {
        $run->value = true;
    });
    $plan->call('legacy-repeat', 5, async () ==> {
        $repeat->value = true;
    });
    $report = await $plan->tickReport($db, $jobs, 100, true);
    invariant(
        $report->hasDueSubMinute &&
            $report->ran === vec['legacy-repeat'] &&
            $repeat->value &&
            !$run->value,
        'Sub-minute ticks ignore minute tasks',
    );
    try {
        await $plan->tick($db, $jobs, 100);
        throw new \RuntimeException('Expected the legacy tick to fail');
    } catch (\LogicException $error) {
        invariant(
            $error->getMessage() === $failure->getMessage() && $run->value,
            'Legacy tick throws original failure only after draining tasks',
        );
    }

    try {
        await $plan->tick($db, $jobs, 160, true);
        throw new \RuntimeException(
            'Expected the concurrent legacy tick to fail',
        );
    } catch (\LogicException $error) {
        invariant(
            $error->getMessage() === $failure->getMessage(),
            'Concurrent legacy tick still surfaces the original failure',
        );
    }
}

final class ScheduleTestGate {
    private bool $open = false;

    public function open(): void {
        $this->open = true;
    }

    public async function wait(): Awaitable<void> {
        // Exercise scheduler turns only. A bad ordering cannot hang the fixture.
        for ($turn = 0; $turn < 1024; $turn++) {
            if ($this->open) return;
            await \HH\RescheduleWaitHandle::create(
                \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
                0,
            );
        }
        invariant_violation('The schedule gate did not open');
    }
}

async function concurrent_schedule_tick(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $plan = new Hacklar\SchedulePlan();
    $journal = new Ref(vec[]);
    $release_first = new ScheduleTestGate();
    $release_earlier = new ScheduleTestGate();
    $earlier_finished = new ScheduleTestGate();
    $barrier_waiting = new ScheduleTestGate();
    $release_barrier = new ScheduleTestGate();
    $tail_finished = new ScheduleTestGate();
    $plan->events()->listen(async $event ==> {
        if ($event->kind === Hacklar\ScheduleEventKind::STARTING)
            $journal->value[] = 'starting:'.$event->name;
    });
    $plan->call('concurrent-first', 60, async () ==> {
        $journal->value[] = 'first entered';
        await $release_first->wait();
        $journal->value[] = 'first finished';
    });
    $plan->call('concurrent-earlier', 60, async () ==> {
        $journal->value[] = 'earlier entered';
        await $release_earlier->wait();
        $journal->value[] = 'earlier failed';
        $earlier_finished->open();
        throw new \LogicException('independent failure');
    });
    $plan->call(
        'concurrent-barrier',
        60,
        async () ==> {
            $journal->value[] = 'barrier entered';
        },
        shape(
            'blocking' => true,
            'after' => async $_ ==> {
                $barrier_waiting->open();
                await $release_barrier->wait();
                $journal->value[] = 'barrier hook failed';
                throw new \RuntimeException('blocking hook failure');
            },
        ),
    );
    $plan->call('concurrent-tail', 60, async () ==> {
        $journal->value[] = 'tail finished';
        $tail_finished->open();
    });

    $pending = $plan->tickReport($db, $jobs, 200, false, true);
    await $barrier_waiting->wait();
    invariant(
        $journal->value ===
            vec[
                'starting:concurrent-first',
                'first entered',
                'starting:concurrent-earlier',
                'earlier entered',
                'starting:concurrent-barrier',
                'barrier entered',
            ],
        'Concurrent bodies start in registration order behind starting events',
    );
    $release_earlier->open();
    await $earlier_finished->wait();
    invariant(
        !C\contains($journal->value, 'tail finished'),
        'Earlier tasks continue while the blocking task holds later work',
    );
    $release_barrier->open();
    await $tail_finished->wait();
    invariant(
        !\HH\Asio\has_finished($pending) &&
            !C\contains($journal->value, 'first finished'),
        'A barrier joins only itself, and the tick joins all outstanding tasks',
    );
    $release_first->open();
    $report = await $pending;
    invariant(
        $journal->value ===
            vec[
                'starting:concurrent-first',
                'first entered',
                'starting:concurrent-earlier',
                'earlier entered',
                'starting:concurrent-barrier',
                'barrier entered',
                'earlier failed',
                'barrier hook failed',
                'starting:concurrent-tail',
                'tail finished',
                'first finished',
            ] &&
            $report->ran === vec['concurrent-first', 'concurrent-tail'] &&
            Vec\map($report->results, $result ==> $result->name) ===
                vec[
                    'concurrent-first',
                    'concurrent-earlier',
                    'concurrent-barrier',
                    'concurrent-tail',
                ] &&
            Vec\map($report->failures, $failure ==> $failure->stage) ===
                vec['task', 'after'],
        'Concurrent results remain in registration order despite failure and completion order',
    );
}
