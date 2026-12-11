namespace Hacklar\Test\Laravel\Integration\Console;

use type HackCompat\Bus\UniqueJob;
use type HackCompat\Queue\UniqueJobEvents;
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Console\Scheduling\Schedule;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\{
    Command,
    Dispatcher as BusDispatcher,
    DispatchResult,
};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\UniqueJobSkipped;
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework tests/Integration/Console/UniqueJobSchedulingTest.php.
 *
 * A queued job is a QueuedCommand named after the job class, and a
 * ShouldBeUnique job passes its HackCompat\Bus\UniqueJob descriptor to
 * Schedule::job(), as a bus command carries no unique settings; each
 * scheduled job gets its own descriptor, as Laravel resolves a new job
 * object per event. Queue::fake() becomes a BusFake bound as the
 * schedule's bus dispatcher, Event::fake([UniqueJobSkipped::class]) a
 * listener on the UniqueJobEvents dispatcher, and the failing queue
 * connection a bus dispatcher that throws. The locks use an array cache.
 */
final class UniqueJobSchedulingTest extends TestCase {
    const string TEST_JOB = 'TestJob';
    const string UNIQUE_TEST_JOB = 'UniqueTestJob';

    public async function testJobsPushedToQueue(): Awaitable<void> {
        $container = self::container();
        $bus = self::fakeBus($container);
        await self::dispatch(
            $container,
            vec[self::TEST_JOB, self::TEST_JOB, self::TEST_JOB, self::TEST_JOB],
        );
        $bus->assertDispatched(self::TEST_JOB, 4);
    }

    public async function testUniqueJobsPushedToQueue(): Awaitable<void> {
        $container = self::container();
        $bus = self::fakeBus($container);
        await self::dispatch(
            $container,
            vec[
                self::UNIQUE_TEST_JOB,
                self::UNIQUE_TEST_JOB,
                self::UNIQUE_TEST_JOB,
                self::UNIQUE_TEST_JOB,
            ],
        );
        $bus->assertDispatched(self::UNIQUE_TEST_JOB, 1);
    }

    public async function testUniqueJobSkippedEventIsDispatchedWhenUniqueJobIsSkipped(
    ): Awaitable<void> {
        $container = self::container();
        $bus = self::fakeBus($container);
        $skipped = new \HH\Lib\Ref(vec[]);
        $events = new Dispatcher<UniqueJobSkipped>();
        $events->listen(async $event ==> {
            $skipped->value[] = $event;
        });
        $container->instance<UniqueJobEvents>(new UniqueJobEvents($events));
        await self::dispatch(
            $container,
            vec[self::UNIQUE_TEST_JOB, self::UNIQUE_TEST_JOB],
        );
        $bus->assertDispatched(self::UNIQUE_TEST_JOB, 1);
        self::assertCount(1, $skipped->value);
        self::assertSame(self::UNIQUE_TEST_JOB, $skipped->value[0]->job->job);
    }

    public async function testUniqueLockIsReleasedWhenPushingToTheQueueFails(
    ): Awaitable<void> {
        $container = self::container();
        $container->instance<BusDispatcher>(new FailingBusDispatcher());
        $event = (new Schedule(null, $container))
            ->job(
                self::job(self::UNIQUE_TEST_JOB),
                null,
                'failing',
                new UniqueJob(self::UNIQUE_TEST_JOB),
            )
            ->name('')
            ->everyMinute();
        try {
            await $event->run($container);
        } catch (\RuntimeException $_) {
            //
        }
        $bus = self::fakeBus($container);
        await self::dispatch($container, vec[self::UNIQUE_TEST_JOB]);
        $bus->assertDispatched(self::UNIQUE_TEST_JOB, 1);
    }

    private static async function dispatch(
        Container $container,
        vec<string> $jobs,
    ): Awaitable<void> {
        $scheduler = new Schedule(null, $container);
        foreach ($jobs as $job) {
            $scheduler->job(
                self::job($job),
                null,
                null,
                $job === self::UNIQUE_TEST_JOB ? new UniqueJob($job) : null,
            )
                ->name('')
                ->everyMinute();
        }
        foreach ($scheduler->events() as $event) {
            await $event->run($container);
        }
    }

    private static function job(string $name): QueuedCommand {
        return new QueuedCommand(shape('name' => $name, 'payload' => ''));
    }

    private static function container(): Container {
        $container = new Container();
        $cache = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict['array' => shape('driver' => 'array')],
            ),
        );
        $container->instance<\Illuminate\Contracts\Cache\Factory>($cache);
        $container->instance<Repository>($cache->store());
        return $container;
    }

    private static function fakeBus(Container $container): BusFake {
        $bus = new BusFake();
        $container->instance<BusDispatcher>($bus);
        return $bus;
    }
}

final class FailingBusDispatcher implements BusDispatcher {

    public function chain(
        vec<\Illuminate\Bus\Chainable> $jobs = vec[],
    ): \Illuminate\Foundation\Bus\PendingChain {
        return new \Illuminate\Foundation\Bus\PendingChain(
            \HH\Lib\C\first($jobs),
            \HH\Lib\Vec\drop($jobs, 1),
            $this,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(
        vec<\HackCompat\Bus\CommandPipe> $_pipes,
    ): this {
        return $this;
    }

    public async function dispatch<T>(
        Command<T> $_command,
    ): Awaitable<DispatchResult<T>> {
        throw new \RuntimeException('Queue unavailable.');
    }

    public async function dispatchSync<T>(
        Command<T> $_command,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<?T> {
        throw new \RuntimeException('Queue unavailable.');
    }

    public async function dispatchNow<T>(
        (function(): Awaitable<T>) $_command,
    ): Awaitable<T> {
        throw new \RuntimeException('Queue unavailable.');
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $_command,
    ): Awaitable<void> {
        throw new \RuntimeException('Queue unavailable.');
    }
}

<<__EntryPoint>>
async function laravel_integration_console_unique_job_scheduling_test(
): Awaitable<void> {
    await (new UniqueJobSchedulingTest())->run();
}
