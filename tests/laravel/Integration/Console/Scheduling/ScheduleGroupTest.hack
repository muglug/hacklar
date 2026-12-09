namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use type Hacklar\{Clock, QueuedCommand};
use type Hacklar\Test\Laravel\Console\Scheduling\{
    FakeApplication,
    FakeEventMutex,
    FakeSchedulingMutex,
};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HH\Lib\Ref;
use type Illuminate\Console\Scheduling\{
    Event,
    EventMutex,
    Schedule,
    SchedulingMutex,
};
use type Illuminate\Container\Container;
use type Illuminate\Support\Stringable;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/ScheduleGroupTest.php.
 *
 * The Schedule facade is a Schedule over a container with fake mutexes,
 * and Carbon::setTestNow is a frozen Hacklar\Clock bound in it. Closures
 * passed to group() receive the schedule, which the facade cases use in
 * place of the facade. Lifecycle callbacks take the event and are async,
 * and finish()/callBeforeCallbacks() take the container. The scheduled job
 * is a Hacklar\QueuedCommand standing in for JobToTestWithSchedule. The
 * data provider's faker values are fixed values. isDue() takes an
 * application environment (FakeApplication) where Laravel takes the app.
 *
 * Left out:
 * - testGroupAppliesEventMacrosToAllEvents,
 *   testGroupAppliesEventMacroCalledBeforeBuiltInAttributes,
 *   testGroupAppliesMultipleEventMacros, testNestedGroupInheritsEventMacros
 *   and testGroupAppliesEventMacrosOnceToPendingSchedules: Event macros
 *   are runtime magic and are not ported.
 */
final class ScheduleGroupTest extends TestCase {
    private Container $container;

    public function __construct() {
        $this->container = self::newContainer();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->container = self::newContainer();
    }

    private static function newContainer(): Container {
        $container = new Container();
        $container->instance<EventMutex>(new FakeEventMutex());
        $container->instance<SchedulingMutex>(new FakeSchedulingMutex());
        return $container;
    }

    private function schedule(): Schedule {
        return new Schedule(null, $this->container);
    }

    public function testGroupCanSetScheduleCronExpression(): void {
        $schedule = $this->schedule();

        $schedule
            ->daily()
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        self::assertSame('0 0 * * *', $events[0]->expression);
    }

    public function testGroupedScheduleCanOverrideGroupCronExpression(): void {
        $schedule = $this->schedule();
        $schedule->daily()->group($schedule ==> {
            $schedule->command('inspire');
            $schedule->command('inspire')->twiceDaily();
        });

        $events = $schedule->events();
        self::assertSame('0 0 * * *', $events[0]->expression);
        self::assertSame('0 1,13 * * *', $events[1]->expression);
    }

    public function testGroupCanSetScheduleRepeatSeconds(): void {
        $schedule = $this->schedule();
        $schedule->everyMinute()
            ->everyThirtySeconds()
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        self::assertSame(30, $events[0]->repeatSeconds);
        self::assertSame('* * * * *', $events[0]->expression);
    }

    public function testGroupedScheduleCanOverrideGroupRepeatSeconds(): void {
        $schedule = $this->schedule();
        $schedule->everyMinute()
            ->everyThirtySeconds()
            ->group($schedule ==> {
                $schedule->command('inspire');
                $schedule->command('inspire')->everyTwentySeconds();
            });

        $events = $schedule->events();
        self::assertSame(30, $events[0]->repeatSeconds);
        self::assertSame('* * * * *', $events[0]->expression);

        self::assertSame(20, $events[1]->repeatSeconds);
        self::assertSame('* * * * *', $events[1]->expression);
    }

    public function testGroupedScheduleCanBeNested(): void {
        $schedule = $this->schedule();
        $schedule->daily()
            ->timezone('UTC')
            ->group($schedule ==> {
                $schedule->command('inspire');
                $schedule->timezone('Asia/Dhaka')
                    ->group($schedule ==> {
                        $schedule->command('inspire');
                    });
            });

        $events = $schedule->events();
        self::assertSame('UTC', $events[0]->timezone);
        self::assertSame('Asia/Dhaka', $events[1]->timezone);
    }

    public function testGroupCanApplyAttributesToSchedules(): void {
        $schedule = $this->schedule();
        $schedule->withAttributes(dict['team' => 'platform'])
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        $events = $schedule->events();

        self::assertSame(dict['team' => 'platform'], $events[0]->attributes);
    }

    public function testGroupAttributesAreNotDuplicatedOnPendingSchedules(
    ): void {
        $schedule = $this->schedule();
        $schedule->withAttributes(dict['team' => 'platform'])
            ->group($schedule ==> {
                $schedule->dailyAt('09:00')->command('inspire');
            });

        $events = $schedule->events();

        self::assertSame(dict['team' => 'platform'], $events[0]->attributes);
        self::assertSame('0 9 * * *', $events[0]->expression);
    }

    public function testGroupAttributesAreMergedWithPendingAttributes(): void {
        $schedule = $this->schedule();
        $schedule->withAttributes(dict['team' => 'platform'])
            ->group($schedule ==> {
                $schedule->withAttributes(
                    dict['tagName' => 'import-premium-podcasts'],
                )
                    ->command('audio:import-podcasts --only-premium');
            });

        $events = $schedule->events();

        self::assertSame(
            dict[
                'team' => 'platform',
                'tagName' => 'import-premium-podcasts',
            ],
            $events[0]->attributes,
        );
    }

    <<DataProvider('groupAttributes')>>
    public function testGroupCanApplyAttributeToSchedules(
        string $property,
        mixed $value,
    ): void {
        $schedule = $this->schedule();
        $pending = $schedule->everyMinute();
        switch ($property) {
            case 'user':
                $pending->user($value as string);
                break;
            case 'timezone':
                $pending->timezone($value as string);
                break;
            case 'onOneServer':
                $pending->onOneServer();
                break;
            case 'environments':
                $pending->environments(
                    \HH\Lib\Vec\map($value as vec<_>, $v ==> $v as string),
                );
                break;
            case 'runInBackground':
                $pending->runInBackground();
                break;
            case 'evenInMaintenanceMode':
                $pending->evenInMaintenanceMode();
                break;
            case 'evenWhenPaused':
                $pending->evenWhenPaused();
                break;
            default:
                $pending->withoutOverlapping($value as int);
        }
        $pending->group($schedule ==> {
            $schedule->command('inspire');
        });

        $event = $schedule->events()[0];

        switch ($property) {
            case 'user':
                self::assertSame($value, $event->user);
                break;
            case 'timezone':
                self::assertSame($value, $event->timezone);
                break;
            case 'onOneServer':
                self::assertSame($value, $event->onOneServer);
                break;
            case 'environments':
                self::assertSame($value, $event->environments);
                break;
            case 'runInBackground':
                self::assertSame($value, $event->runInBackground);
                break;
            case 'evenInMaintenanceMode':
                self::assertSame($value, $event->evenInMaintenanceMode);
                break;
            case 'evenWhenPaused':
                self::assertSame($value, $event->evenWhenPaused);
                break;
            default:
                self::assertSame($value, $event->expiresAt);
                self::assertTrue($event->withoutOverlapping);
                self::assertTrue($event->releaseOnTerminationSignals);
        }
    }

    public function groupAttributes(): vec<(string, mixed)> {
        return vec[
            tuple('user', 'forge'),
            tuple('timezone', 'America/Chicago'),
            tuple('onOneServer', true),
            tuple('environments', vec['local', 'staging']),
            tuple('runInBackground', true),
            tuple('evenInMaintenanceMode', true),
            tuple('evenWhenPaused', true),
            tuple('withoutOverlapping', 1200),
        ];
    }

    <<DataProvider('scheduleTestCases')>>
    public async function testGroupedScheduleExecution(
        \DateTimeImmutable $time,
        dict<string, bool> $expected,
        string $description,
    ): Awaitable<void> {
        $clock = new Clock('UTC');
        $clock->setTestNow($time);
        $this->container->instance<Clock>($clock);
        $app = new FakeApplication('testing');
        $schedule = $this->schedule();

        $schedule->days(vec[1, 2, 3, 4, 5, 6])
            ->group($schedule ==> {
                $schedule->between('07:00', '08:00')
                    ->group($schedule ==> {
                        $schedule->call(async () ==> 'Task 1')->everyMinute();
                        $schedule->call(async () ==> 'Task 2')
                            ->everyFiveMinutes();
                    });

                $schedule->call(async () ==> 'Task 3')->at('08:05');
            });

        $events = $schedule->events();

        $index = 0;
        foreach ($expected as $task => $shouldRun) {
            $event = $events[$index];
            $filtersPass = await $event->filtersPass();
            $isDue = await $event->isDue($app);
            self::assertSame(
                $shouldRun,
                $filtersPass && $isDue,
                '['.
                $description.
                '] '.
                $task.
                ' should '.
                ($shouldRun ? 'run' : 'not run'),
            );
            $index++;
        }
    }

    public function scheduleTestCases(
    ): vec<(\DateTimeImmutable, dict<string, bool>, string)> {
        $utc = new \DateTimeZone('UTC');
        return vec[
            tuple(
                new \DateTimeImmutable('2024-01-01 07:30:00', $utc),
                dict['Task 1' => true, 'Task 2' => true, 'Task 3' => false],
                'Tasks at 07:30',
            ),
            tuple(
                new \DateTimeImmutable('2024-01-01 08:05:00', $utc),
                dict['Task 1' => false, 'Task 2' => false, 'Task 3' => true],
                'Tasks at 08:05',
            ),
        ];
    }

    public function testGroupedPendingEventAttribute(): void {
        $schedule = $this->schedule();
        $schedule->weekdays()->group($schedule ==> {
            // this is event, not pending attribute
            $schedule->command('inspire')->at('00:00');
            // this is pending attribute
            $schedule->at('01:00')->command('inspire');
            // this goes back to group pending attribute
            $schedule->command('inspire');
        });

        $events = $schedule->events();
        self::assertSame('0 0 * * 1-5', $events[0]->expression);
        self::assertSame('0 1 * * 1-5', $events[1]->expression);
        self::assertSame('* * * * 1-5', $events[2]->expression);
    }

    public function testGroupedPendingEventAttributesWithoutOverlapping(
    ): void {
        $schedule = $this->schedule();
        $schedule->weekdays()->withoutOverlapping()->group($schedule ==> {
            // this is event, not pending attribute
            $schedule->command('inspire')->at('14:00');
            // this is pending attribute
            $schedule->at('03:00')->command('inspire');
            // this goes back to group pending attribute
            $schedule->command('inspire');
            // this is pending attribute
            $schedule->job(new QueuedCommand(shape(
                'name' => 'JobToTestWithSchedule',
                'payload' => '',
            )))
                ->at('04:00');
        });

        $events = $schedule->events();
        self::assertSame('0 14 * * 1-5', $events[0]->expression);
        self::assertSame('0 3 * * 1-5', $events[1]->expression);
        self::assertSame('* * * * 1-5', $events[2]->expression);
        self::assertSame('0 4 * * 1-5', $events[3]->expression);
    }

    public function testGroupCanOptOutOfReleaseOnTerminationSignals(): void {
        $schedule = $this->schedule();
        $schedule->daily()
            ->withoutOverlapping(1440, false)
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        self::assertTrue($events[0]->withoutOverlapping);
        self::assertFalse($events[0]->releaseOnTerminationSignals);
    }

    public async function testGroupAppliesOnFailureCallbackToAllEvents(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->onFailure(async $_ ==> {
                $calls->value[] = 'group-failure';
            })
            ->group($schedule ==> {
                $schedule->command('inspire');
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        self::assertCount(2, $events);

        await $events[0]->finish($this->container, 1);
        await $events[1]->finish($this->container, 1);

        self::assertSame(vec['group-failure', 'group-failure'], $calls->value);
    }

    public async function testGroupOnFailureCallbackDoesNotRunOnSuccess(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->onFailure(async $_ ==> {
                $calls->value[] = 'group-failure';
            })
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        await $schedule->events()[0]->finish($this->container, 0);

        self::assertSame(vec[], $calls->value);
    }

    public async function testGroupAppliesOnSuccessCallbackToAllEvents(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->onSuccess(async $_ ==> {
                $calls->value[] = 'group-success';
            })
            ->group($schedule ==> {
                $schedule->command('inspire');
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        await $events[0]->finish($this->container, 0);
        await $events[1]->finish($this->container, 0);

        self::assertSame(vec['group-success', 'group-success'], $calls->value);
    }

    public async function testGroupAppliesBeforeAndAfterCallbacksToAllEvents(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->before(async $_ ==> {
                $calls->value[] = 'before';
            })
            ->after(async $_ ==> {
                $calls->value[] = 'after';
            })
            ->then(async $_ ==> {
                $calls->value[] = 'then';
            })
            ->group($schedule ==> {
                $schedule->command('inspire');
            });

        $events = $schedule->events();
        await $events[0]->callBeforeCallbacks($this->container);
        await $events[0]->finish($this->container, 0);

        self::assertSame(vec['before', 'after', 'then'], $calls->value);
    }

    public async function testGroupAppliesAfterCallbackOnceToPendingSchedules(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule
            ->after(async $_ ==> {
                $calls->value[] = 'after';
            })
            ->group($schedule ==> {
                $schedule->at('09:00')->command('inspire');
            });

        $events = $schedule->events();
        await $events[0]->finish($this->container, 0);

        self::assertSame(vec['after'], $calls->value);
        self::assertSame('0 9 * * *', $events[0]->expression);
    }

    public async function testGroupCallbacksCombineWithEventLevelCallbacks(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->onFailure(async $_ ==> {
                $calls->value[] = 'group';
            })
            ->group($schedule ==> {
                $schedule->command('inspire')
                    ->onFailure(async $_ ==> {
                        $calls->value[] = 'event';
                    });
            });

        await $schedule->events()[0]->finish($this->container, 1);

        self::assertSame(vec['group', 'event'], $calls->value);
    }

    public async function testNestedGroupInheritsLifecycleCallbacks(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule->daily()
            ->onFailure(async $_ ==> {
                $calls->value[] = 'outer';
            })
            ->group($schedule ==> {
                $schedule->command('inspire');
                $schedule->weekly()
                    ->onFailure(async $_ ==> {
                        $calls->value[] = 'inner';
                    })
                    ->group($schedule ==> {
                        $schedule->command('inspire');
                    });
            });

        $events = $schedule->events();
        self::assertCount(2, $events);

        await $events[0]->finish($this->container, 1);
        self::assertSame(vec['outer'], $calls->value);

        await $events[1]->finish($this->container, 1);
        self::assertSame(vec['outer', 'outer', 'inner'], $calls->value);
    }

    public async function testNestedGroupInheritsLifecycleCallbacksOnce(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule
            ->after(async $_ ==> {
                $calls->value[] = 'outer';
            })
            ->group($schedule ==> {
                $schedule
                    ->after(async $_ ==> {
                        $calls->value[] = 'inner';
                    })
                    ->group($schedule ==> {
                        $schedule->command('inspire');
                    });
            });

        await $schedule->events()[0]->finish($this->container, 0);

        self::assertSame(vec['outer', 'inner'], $calls->value);
    }

    public async function testGroupCanStartWithLifecycleCallbackWithoutFrequency(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule
            ->before(async $_ ==> {
                $calls->value[] = 'before';
            })
            ->onSuccess(async $_ ==> {
                $calls->value[] = 'success';
            })
            ->onFailure(async $_ ==> {
                $calls->value[] = 'failure';
            })
            ->group($schedule ==> {
                $schedule->command('inspire')->daily();
                $schedule->command('inspire')->weekly();
            });

        $events = $schedule->events();
        self::assertCount(2, $events);
        self::assertSame('0 0 * * *', $events[0]->expression);
        self::assertSame('0 0 * * 0', $events[1]->expression);

        await $events[0]->callBeforeCallbacks($this->container);
        await $events[0]->finish($this->container, 0);
        await $events[1]->callBeforeCallbacks($this->container);
        await $events[1]->finish($this->container, 1);

        self::assertSame(
            vec['before', 'success', 'before', 'failure'],
            $calls->value,
        );
    }

    public async function testGroupCanStartWithOutputCallbackWithoutFrequency(
    ): Awaitable<void> {
        $calls = new Ref(vec<string>[]);

        $schedule = $this->schedule();
        $schedule
            ->onFailureWithOutput(
                async (Event $_, Stringable $output) ==> {
                    $calls->value[] = 'failure:'.$output->toString();
                },
            )
            ->group($schedule ==> {
                $schedule->command('inspire')->daily();
            });

        $events = $schedule->events();
        self::assertCount(1, $events);
        self::assertSame('0 0 * * *', $events[0]->expression);

        await $events[0]->finish($this->container, 1);

        self::assertCount(1, $calls->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_group_test(
): Awaitable<void> {
    await (new ScheduleGroupTest())->run();
}
