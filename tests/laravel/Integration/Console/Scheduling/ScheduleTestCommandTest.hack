namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{IO, Str};
use type Hacklar\{Clock, QueuedCommand};
use type Hacklar\Test\Laravel\Console\Scheduling\{
    FakeEventMutex,
    FakeSchedulingMutex,
};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Console\Scheduling\{
    EventMutex,
    Schedule,
    ScheduleTestCommand,
    SchedulingMutex,
};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\Dispatcher as BusDispatcher;
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/ScheduleTestCommandTest.php.
 *
 * The schedule takes a container with fake mutexes, a frozen
 * Hacklar\Clock at the start of a year (Carbon::setTestNow), a faked bus
 * for the scheduled job and the console Application, so the scheduled
 * bar:command runs in this process. BarCommandStub is a bar:command
 * registered on that console; BarJobStub is a Hacklar\QueuedCommand named
 * after it. artisan(ScheduleTestCommand::class, ...) runs schedule:test
 * through the console and returns its exit code and output; the choice is
 * answered on the scripted input. The Artisan script is artisan.hack, so
 * the expected command line uses Artisan::artisanBinary() rather than
 * 'artisan'. Nothing is left out.
 */
final class ScheduleTestCommandTest extends TestCase {
    const string BAR_JOB_STUB = 'BarJobStub';

    private Container $container;
    private Artisan $console;
    private Schedule $schedule;

    public function __construct() {
        list($this->container, $this->console) = self::services();
        $this->schedule = new Schedule(null, $this->container);
        (new ScheduleTestCommand($this->schedule, $this->container))
            ->register($this->console);
    }

    <<__Override>>
    protected function setUp(): void {
        list($this->container, $this->console) = self::services();
        $this->schedule = new Schedule(null, $this->container);
        (new ScheduleTestCommand($this->schedule, $this->container))
            ->register($this->console);
    }

    private static function services(): (Container, Artisan) {
        $container = new Container();
        $container->instance<EventMutex>(new FakeEventMutex());
        $container->instance<SchedulingMutex>(new FakeSchedulingMutex());
        $container->instance<Clock>(new Clock('UTC', 1704067200));
        $container->instance<BusDispatcher>(new BusFake());
        $console = new Artisan();
        // BarCommandStub
        $console->options('bar:command', 0, 0, dict[], async $_ ==> {});
        $container->instance<Artisan>($console);
        return tuple($container, $console);
    }

    public async function testRunNoDefinedCommands(): Awaitable<void> {
        list($status, $output) = await $this->artisan(vec[]);

        self::assertSame(0, $status);
        self::assertStringContainsString(
            'No scheduled commands have been defined.',
            $output,
        );
    }

    public async function testRunNoMatchingCommand(): Awaitable<void> {
        $this->schedule->command('bar:command');

        list($status, $output) =
            await $this->artisan(vec['--name=missing:command']);

        self::assertSame(0, $status);
        self::assertStringContainsString(
            'No matching scheduled command found.',
            $output,
        );
    }

    public async function testRunUsingNameOption(): Awaitable<void> {
        $this->defineCommands();

        list($status, $output) =
            await $this->artisan(vec['--name=bar:command']);
        self::assertSame(0, $status);
        self::assertStringContainsString(
            'Running ['.Artisan::artisanBinary().' bar:command]',
            $output,
        );

        list($status, $output) =
            await $this->artisan(vec['--name='.self::BAR_JOB_STUB]);
        self::assertSame(0, $status);
        self::assertStringContainsString(
            Str\format('Running [%s]', self::BAR_JOB_STUB),
            $output,
        );

        list($status, $output) = await $this->artisan(vec['--name=callback']);
        self::assertSame(0, $status);
        self::assertStringContainsString('Running [callback]', $output);
    }

    public async function testRunUsingChoices(): Awaitable<void> {
        $this->defineCommands();

        list($status, $output) = await $this->artisan(vec[], "callback\n");

        self::assertSame(0, $status);
        self::assertStringContainsString(
            'Which command would you like to run?',
            $output,
        );
        self::assertStringContainsString(
            Artisan::formatCommandString('bar:command'),
            $output,
        );
        self::assertStringContainsString(self::BAR_JOB_STUB, $output);
        self::assertStringContainsString('Running [callback]', $output);
    }

    private function defineCommands(): void {
        $this->schedule->command('bar:command')->name('bar-command');
        $this->schedule->job(new QueuedCommand(shape(
            'name' => self::BAR_JOB_STUB,
            'payload' => '',
        )));
        $this->schedule->call(async () ==> true)->name('callback');
    }

    private async function artisan(
        vec<string> $options,
        ?string $answers = null,
    ): Awaitable<(int, string)> {
        $output = new IO\MemoryHandle();
        $status = await $this->console->run(
            \HH\Lib\Vec\concat(vec['schedule:test'], $options),
            OutputStyle::scripted(
                new IO\MemoryHandle($answers ?? ''),
                $output,
                $output,
                $answers is nonnull,
            ),
        );
        return tuple($status, $output->getBuffer());
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_test_command_test(
): Awaitable<void> {
    await (new ScheduleTestCommandTest())->run();
}
