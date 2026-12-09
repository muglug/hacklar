namespace Hacklar\Test\Laravel\Integration\Console;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Scheduling\{Event, Schedule};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\Dispatcher as BusDispatcher;
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework tests/Integration/Console/JobSchedulingTest.php.
 *
 * A queued job is a QueuedCommand queue entry named after the job class;
 * the job's default queue and connection are set with onQueue() and
 * onConnection(), as the upstream jobs' constructors do. Queue::fake()
 * becomes a BusFake bound as the schedule's bus dispatcher, and the pushed
 * queue and connection are read from the recorded QueuedCommand. The
 * event mutex uses an array cache.
 *
 * Left out:
 * - testJobQueuingRespectsQueueRoutes: Queue::route() is applied by the
 *   queue manager when it pushes, after the bus fake has recorded the
 *   job, so the fake cannot observe the routed queue.
 */
final class JobSchedulingTest extends TestCase {
    const string JOB_WITH_DEFAULT_QUEUE = 'JobWithDefaultQueue';
    const string JOB_WITH_DEFAULT_QUEUE_TWO = 'JobWithDefaultQueueTwo';
    const string JOB_WITHOUT_DEFAULT_QUEUE = 'JobWithoutDefaultQueue';
    const string JOB_WITH_DEFAULT_CONNECTION = 'JobWithDefaultConnection';
    const string JOB_WITHOUT_DEFAULT_CONNECTION = 'JobWithoutDefaultConnection';

    public async function testJobQueuingRespectsJobQueue(): Awaitable<void> {
        list($scheduler, $container, $bus) = self::scheduler();

        $scheduler->job(
            self::job(self::JOB_WITH_DEFAULT_QUEUE)->onQueue('test-queue'),
        )
            ->name('')
            ->everyMinute();
        $scheduler->job(
            self::job(self::JOB_WITH_DEFAULT_QUEUE_TWO)
                ->onQueue('test-queue-two'),
            'another-queue',
        )
            ->name('')
            ->everyMinute();
        $scheduler->job(self::job(self::JOB_WITHOUT_DEFAULT_QUEUE))
            ->name('')
            ->everyMinute();

        await self::runEvents($scheduler->events(), $container);

        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_QUEUE,
                $job ==> ($job as QueuedCommand)->queue === 'test-queue',
            ),
        );
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_QUEUE_TWO,
                $job ==> ($job as QueuedCommand)->queue === 'another-queue',
            ),
        );
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITHOUT_DEFAULT_QUEUE,
                $job ==> ($job as QueuedCommand)->queue is null,
            ),
        );
        self::assertEmpty(
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_QUEUE_TWO,
                $job ==> ($job as QueuedCommand)->queue === 'test-queue-two',
            ),
        );
    }

    public async function testJobQueuingRespectsJobConnection(
    ): Awaitable<void> {
        list($scheduler, $container, $bus) = self::scheduler();

        $scheduler->job(
            self::job(self::JOB_WITH_DEFAULT_CONNECTION)
                ->onConnection('test-connection'),
        )
            ->name('')
            ->everyMinute();
        $scheduler->job(
            self::job(self::JOB_WITH_DEFAULT_CONNECTION)
                ->onConnection('test-connection'),
            null,
            'foo',
        )
            ->name('')
            ->everyMinute();
        $scheduler->job(self::job(self::JOB_WITHOUT_DEFAULT_CONNECTION))
            ->name('')
            ->everyMinute();
        $scheduler
            ->job(self::job(self::JOB_WITHOUT_DEFAULT_CONNECTION), null, 'bar')
            ->name('')
            ->everyMinute();

        await self::runEvents($scheduler->events(), $container);

        $connection = (mixed $job, ?string $name) ==>
            ($job as QueuedCommand)->connection === $name;
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_CONNECTION,
                $job ==> $connection($job, 'test-connection'),
            ),
        );
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_CONNECTION,
                $job ==> $connection($job, 'foo'),
            ),
        );
        self::assertCount(
            0,
            $bus->dispatched(
                self::JOB_WITH_DEFAULT_CONNECTION,
                $job ==> $connection($job, null),
            ),
        );
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITHOUT_DEFAULT_CONNECTION,
                $job ==> $connection($job, null),
            ),
        );
        self::assertCount(
            1,
            $bus->dispatched(
                self::JOB_WITHOUT_DEFAULT_CONNECTION,
                $job ==> $connection($job, 'bar'),
            ),
        );
    }

    private static function job(string $name): QueuedCommand {
        return new QueuedCommand(shape('name' => $name, 'payload' => ''));
    }

    private static function scheduler(): (Schedule, Container, BusFake) {
        $container = new Container();
        $container->instance<\Illuminate\Contracts\Cache\Factory>(
            new \Illuminate\Cache\CacheManager(
                new Container(),
                shape(
                    'default' => 'array',
                    'stores' => dict['array' => shape('driver' => 'array')],
                ),
            ),
        );
        $bus = new BusFake();
        $container->instance<BusDispatcher>($bus);
        return tuple(new Schedule(null, $container), $container, $bus);
    }

    private static async function runEvents(
        vec<Event> $events,
        Container $container,
    ): Awaitable<void> {
        foreach ($events as $event) {
            await $event->run($container);
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_console_job_scheduling_test(
): Awaitable<void> {
    await (new JobSchedulingTest())->run();
}
