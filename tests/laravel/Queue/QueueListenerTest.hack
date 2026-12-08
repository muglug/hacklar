namespace Hacklar\Test\Laravel\Queue;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Process\{Factory, PendingProcess};
use type Illuminate\Queue\{Listener, ListenerOptions, WorkerMemoryLimit};
use type Illuminate\Support\ProcessUtils;

/**
 * Port of laravel/framework tests/Queue/QueueListenerTest.php.
 *
 * Laravel checks a Symfony Process through doubles; here the listener
 * makes an Illuminate\Process PendingProcess over a faked process
 * factory, and a Listener subclass records memoryExceeded() and stop().
 * The command is a shell command line (Application::formatCommandString's
 * form), backoff is a list of delays, and the environment is the child's
 * APP_ENV rather than an --env option (see Listener). The Windows quoting
 * branches are left out.
 */
final class QueueListenerTest extends TestCase {
    private static function commandLine(string $arguments): string {
        return Artisan::phpBinary().' '.Artisan::artisanBinary().' '.$arguments;
    }

    private static function quoted(string ...$arguments): string {
        return \HH\Lib\Str\join(
            \HH\Lib\Vec\map(
                $arguments,
                $argument ==> ProcessUtils::escapeArgument($argument),
            ),
            ' ',
        );
    }

    public async function testRunProcessCallsProcess(): Awaitable<void> {
        $processes = (new Factory())->fake();
        $listener = new QueueListenerTestListener(__DIR__, $processes, false);

        await $listener->runProcess(
            $processes->newPendingProcess()->command('true'),
            1,
        );

        $processes->assertRanTimes('true', 1);
        self::assertSame(vec[1], $listener->memoryChecks);
        self::assertFalse($listener->stopped);
    }

    public async function testListenerStopsWhenMemoryIsExceeded(
    ): Awaitable<void> {
        $processes = (new Factory())->fake();
        $listener = new QueueListenerTestListener(__DIR__, $processes, true);

        await $listener->runProcess(
            $processes->newPendingProcess()->command('true'),
            1,
        );

        $processes->assertRanTimes('true', 1);
        self::assertTrue($listener->stopped);
    }

    public function testMakeProcessCorrectlyFormatsCommandLine(): void {
        $listener = new Listener(__DIR__);
        $options = new ListenerOptions();
        $options->backoff = vec[1];
        $options->memory = 2;
        $options->timeout = 3;
        $process = $listener->makeProcess('connection', 'queue', $options);

        self::assertInstanceOf(PendingProcess::class, $process);
        self::assertSame(__DIR__, $process->path);
        self::assertSame(3.0, $process->timeout);
        self::assertSame(
            self::commandLine(self::quoted(
                'queue:work',
                'connection',
                '--once',
                '--name=default',
                '--queue=queue',
                '--backoff=1',
                '--memory=2',
                '--sleep=3',
                '--tries=1',
            )),
            $process->command,
        );
        self::assertSame(dict[], $process->environment);
    }

    public function testMakeProcessCorrectlyFormatsCommandLineWithAnEnvironmentSpecified(
    ): void {
        $listener = new Listener(__DIR__);
        $options = new ListenerOptions('default', 'test');
        $options->backoff = vec[1];
        $options->memory = 2;
        $options->timeout = 3;
        $process = $listener->makeProcess('connection', 'queue', $options);

        self::assertSame(__DIR__, $process->path);
        self::assertSame(3.0, $process->timeout);
        self::assertSame(
            self::commandLine(self::quoted(
                'queue:work',
                'connection',
                '--once',
                '--name=default',
                '--queue=queue',
                '--backoff=1',
                '--memory=2',
                '--sleep=3',
                '--tries=1',
            )),
            $process->command,
        );
        self::assertSame(dict['APP_ENV' => 'test'], $process->environment);
    }

    public function testMakeProcessCorrectlyFormatsCommandLineWhenTheConnectionIsNotSpecified(
    ): void {
        $listener = new Listener(__DIR__);
        $options = new ListenerOptions('default', 'test');
        $options->backoff = vec[1];
        $options->memory = 2;
        $options->timeout = 3;
        $process = $listener->makeProcess(null, 'queue', $options);

        self::assertSame(__DIR__, $process->path);
        self::assertSame(3.0, $process->timeout);
        self::assertSame(
            self::commandLine(self::quoted(
                'queue:work',
                '--once',
                '--name=default',
                '--queue=queue',
                '--backoff=1',
                '--memory=2',
                '--sleep=3',
                '--tries=1',
            )),
            $process->command,
        );
        self::assertSame(dict['APP_ENV' => 'test'], $process->environment);
    }
}

// Records the memory checks and stop() instead of exiting.
final class QueueListenerTestListener extends Listener {
    public vec<WorkerMemoryLimit> $memoryChecks = vec[];
    public bool $stopped = false;

    public function __construct(
        string $commandPath,
        Factory $processes,
        private bool $exceeded,
    ) {
        parent::__construct($commandPath, $processes);
    }

    <<__Override>>
    public function memoryExceeded(WorkerMemoryLimit $memoryLimit): bool {
        $this->memoryChecks[] = $memoryLimit;
        return $this->exceeded;
    }

    <<__Override>>
    public function stop(): void {
        $this->stopped = true;
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_listener_test(): Awaitable<void> {
    await (new QueueListenerTest())->run();
}
