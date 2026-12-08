namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\Console\Scheduling\FakeCacheFactory;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application;
use type Illuminate\Console\Scheduling\{
    CacheEventMutex,
    CacheSchedulingMutex,
    EventMutex,
    Schedule,
    SchedulingMutex,
};
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Console/ConsoleEventSchedulerTest.php.
 *
 * The schedule takes its container instead of the global one. call()
 * takes a closure, so testCallCreatesNewJobWithTimezone schedules one
 * where Laravel passes a callable string. Left out:
 * testCreateNewArtisanCommandUsingCommandClass,
 * testCreateNewArtisanCommandUsingCommandClassObject,
 * testItUsesCommandDescriptionAsEventDescription and
 * testItShouldBePossibleToOverwriteTheDescription, as command() takes a
 * command line, not a Command class or object.
 */
final class ConsoleEventSchedulerTest extends TestCase {
    private Container $container;
    private Schedule $schedule;

    public function __construct() {
        list($this->container, $this->schedule) = self::newSchedule();
    }

    <<__Override>>
    protected function setUp(): void {
        list($this->container, $this->schedule) = self::newSchedule();
    }

    private static function newSchedule(): (Container, Schedule) {
        $container = new Container();

        $cache = new FakeCacheFactory();

        $container->instance<EventMutex>(new CacheEventMutex($cache));

        $container->instance<SchedulingMutex>(new CacheSchedulingMutex($cache));

        $schedule = new Schedule(null, $container);
        $container->instance<Schedule>($schedule);
        return tuple($container, $schedule);
    }

    public function testMutexCanReceiveCustomStore(): void {
        $this->schedule->useCache('test');

        self::assertSame(
            'test',
            ($this->container->make<EventMutex>() as CacheEventMutex)->store,
        );
        self::assertSame(
            'test',
            ($this->container->make<SchedulingMutex>() as CacheSchedulingMutex)
                ->store,
        );
    }

    public function testExecCreatesNewCommand(): void {
        $escape = '\'';
        $escapeReal = '"';

        $schedule = $this->schedule;
        $schedule->exec('path/to/command');
        $schedule->exec('path/to/command -f --foo="bar"');
        $schedule->exec('path/to/command', dict[0 => '-f']);
        $schedule->exec('path/to/command', dict['--foo' => 'bar']);
        $schedule->exec('path/to/command', dict[0 => '-f', '--foo' => 'bar']);
        $schedule->exec('path/to/command', dict['--title' => 'A "real" test']);
        $schedule->exec('path/to/command', dict[0 => vec['one', 'two']]);
        $schedule->exec('path/to/command', dict[0 => '-1 minute']);
        $schedule->exec('path/to/command', dict['foo' => vec['bar', 'baz']]);
        $schedule->exec('path/to/command', dict['--foo' => vec['bar', 'baz']]);
        $schedule->exec('path/to/command', dict['-F' => vec['bar', 'baz']]);

        $events = $schedule->events();
        self::assertSame('path/to/command', $events[0]->command);
        self::assertSame('path/to/command -f --foo="bar"', $events[1]->command);
        self::assertSame('path/to/command -f', $events[2]->command);
        self::assertSame(
            "path/to/command --foo={$escape}bar{$escape}",
            $events[3]->command,
        );
        self::assertSame(
            "path/to/command -f --foo={$escape}bar{$escape}",
            $events[4]->command,
        );
        self::assertSame(
            "path/to/command --title={$escape}A {$escapeReal}real{$escapeReal} test{$escape}",
            $events[5]->command,
        );
        self::assertSame(
            "path/to/command {$escape}one{$escape} {$escape}two{$escape}",
            $events[6]->command,
        );
        self::assertSame(
            "path/to/command {$escape}-1 minute{$escape}",
            $events[7]->command,
        );
        self::assertSame(
            "path/to/command {$escape}bar{$escape} {$escape}baz{$escape}",
            $events[8]->command,
        );
        self::assertSame(
            "path/to/command --foo={$escape}bar{$escape} --foo={$escape}baz{$escape}",
            $events[9]->command,
        );
        self::assertSame(
            "path/to/command -F {$escape}bar{$escape} -F {$escape}baz{$escape}",
            $events[10]->command,
        );
    }

    public function testExecCreatesNewCommandWithTimezone(): void {
        $schedule = new Schedule('UTC', $this->container);
        $schedule->exec('path/to/command');
        $events = $schedule->events();
        self::assertSame('UTC', $events[0]->timezone);

        $schedule = new Schedule('Asia/Tokyo', $this->container);
        $schedule->exec('path/to/command');
        $events = $schedule->events();
        self::assertSame('Asia/Tokyo', $events[0]->timezone);
    }

    public function testCommandCreatesNewArtisanCommand(): void {
        $schedule = $this->schedule;
        $schedule->command('queue:listen');
        $schedule->command('queue:listen --tries=3');
        $schedule->command('queue:listen', dict['--tries' => 3]);

        $events = $schedule->events();
        $phpBinary = Application::phpBinary();
        $artisanBinary = Application::artisanBinary();
        self::assertEquals(
            $phpBinary.' '.$artisanBinary.' queue:listen',
            $events[0]->command,
        );
        self::assertEquals(
            $phpBinary.' '.$artisanBinary.' queue:listen --tries=3',
            $events[1]->command,
        );
        self::assertEquals(
            $phpBinary.' '.$artisanBinary.' queue:listen --tries=3',
            $events[2]->command,
        );
    }

    public function testCallCreatesNewJobWithTimezone(): void {
        $schedule = new Schedule('UTC', $this->container);
        $schedule->call(async () ==> null);
        $events = $schedule->events();
        self::assertSame('UTC', $events[0]->timezone);

        $schedule = new Schedule('Asia/Tokyo', $this->container);
        $schedule->call(async () ==> null);
        $events = $schedule->events();
        self::assertSame('Asia/Tokyo', $events[0]->timezone);
    }
}

<<__EntryPoint>>
async function laravel_console_event_scheduler_test(): Awaitable<void> {
    await (new ConsoleEventSchedulerTest())->run();
}
