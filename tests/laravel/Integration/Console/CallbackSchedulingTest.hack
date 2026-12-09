namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\IO;
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\Console\Scheduling\FakeApplication;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Console\Events\ScheduledTaskFailed;
use type Illuminate\Console\Scheduling\{
    CacheEventMutex,
    CacheSchedulingMutex,
    EventMutex,
    Schedule,
    ScheduleRunCommand,
    SchedulingMutex,
};
use type Illuminate\Container\Container;

// The anonymous cache factory: every store name is one array repository.
final class CallbackSchedulingTestCache
    implements \Illuminate\Contracts\Cache\Factory {
    public Repository $store;

    public function __construct() {
        $this->store = new Repository(new ArrayStore(true));
    }

    public function store(?string $_name = null): Repository {
        return $this->store;
    }
}

/**
 * Port of laravel/framework tests/Integration/Console/CallbackSchedulingTest.php.
 *
 * The cache event and scheduling mutexes over the anonymous cache factory
 * are bound in the container the schedule reads them from, and
 * artisan('schedule:run') runs ScheduleRunCommand through a console
 * Application. The ScheduledTaskFailed listener is on the schedule's typed
 * event dispatcher. Callbacks are async. Nothing is left out.
 */
final class CallbackSchedulingTest extends TestCase {
    private Ref<vec<string>> $log;
    private Container $container;

    public function __construct() {
        $this->log = new Ref(vec[]);
        $this->container = self::services();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->log = new Ref(vec[]);
        $this->container = self::services();
    }

    private static function services(): Container {
        $container = new Container();
        $cache = new CallbackSchedulingTestCache();
        $container->instance<Repository>($cache->store);
        $container->instance<EventMutex>(new CacheEventMutex($cache));
        $container->instance<SchedulingMutex>(new CacheSchedulingMutex($cache));
        $container->instance<Clock>(new Clock('UTC', 1704725100));
        return $container;
    }

    public async function testExecutionOrder(): Awaitable<void> {
        $schedule = new Schedule(null, $this->container);
        $schedule->call($this->callLogger('call'))
            ->after($this->logger('after 1'))
            ->before($this->logger('before 1'))
            ->after($this->logger('after 2'))
            ->before($this->logger('before 2'));

        await $this->artisan($schedule);

        $this->assertLogged(
            'before 1',
            'before 2',
            'call',
            'after 1',
            'after 2',
        );
    }

    public function testCallbacksCannotRunInBackground(): void {
        $schedule = new Schedule(null, $this->container);
        self::assertThrows(
            \RuntimeException::class,
            () ==>
                $schedule->call($this->callLogger('call'))->runInBackground(),
        );
    }

    public async function testExceptionHandlingInCallback(): Awaitable<void> {
        $schedule = new Schedule(null, $this->container);
        $event = $schedule->call($this->callLogger('call'))
            ->name('test-event')
            ->withoutOverlapping();

        // Set up "before" and "after" hooks to ensure they're called
        $event->before($this->logger('before'))->after($this->logger('after'));

        // Register a hook to validate that the mutex was initially created
        $mutexWasCreated = new Ref(false);
        $event->before(async $event ==> {
            $mutexWasCreated->value = await $event->mutex->exists($event);
        });

        // We'll trigger an exception in an "after" hook to test exception
        // handling
        $event->after(async $_ ==> {
            throw new \RuntimeException();
        });

        // Because exceptions are caught by the ScheduleRunCommand, we need
        // to listen for the "failed" event to check whether our exception
        // was actually thrown
        $failed = new Ref(false);
        $schedule->eventDispatcher()->listen(async $failure ==> {
            if ($failure is ScheduledTaskFailed && $failure->task === $event)
                $failed->value = true;
            return null;
        });

        await $this->artisan($schedule);

        // Hooks and execution should happen in correct order
        $this->assertLogged('before', 'call', 'after');

        // Our exception should have resulted in a failure event
        self::assertTrue($failed->value);

        // Validate that the mutex was originally created, but that it's
        // since been removed (even though an exception was thrown)
        self::assertTrue($mutexWasCreated->value);
        self::assertFalse(await $event->mutex->exists($event));
    }

    private async function artisan(Schedule $schedule): Awaitable<void> {
        $console = new Artisan();
        (
            new ScheduleRunCommand(
                $schedule,
                $this->container->make<Repository>(),
                new FakeApplication('testing'),
                $this->container,
                null,
                $this->container->make<Clock>(),
            )
        )->register($console);
        await $console->run(
            vec['schedule:run'],
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                false,
            ),
        );
    }

    private function callLogger(
        string $message,
    ): (function(): Awaitable<mixed>) {
        $log = $this->log;
        return async () ==> {
            $log->value[] = $message;
            return null;
        };
    }

    private function logger(string $message): (function(
        \Illuminate\Console\Scheduling\Event,
    ): Awaitable<void>) {
        $log = $this->log;
        return async $_ ==> {
            $log->value[] = $message;
        };
    }

    private function assertLogged(string ...$message): void {
        self::assertEquals(vec($message), $this->log->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_console_callback_scheduling_test(
): Awaitable<void> {
    await (new CallbackSchedulingTest())->run();
}
