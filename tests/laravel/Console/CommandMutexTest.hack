namespace Hacklar\Test\Laravel\Console;

use type Hacklar\OptionType;
use type Hacklar\Test\Laravel\Console\Scheduling\FakeCacheFactory;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\{
    CacheCommandMutex,
    Command,
    CommandInput,
    CommandMutex,
    OutputStyle,
};
use type Illuminate\Contracts\Console\Isolatable;
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework tests/Console/CommandMutexTest.php.
 *
 * The anonymous Isolatable command is CommandMutexTestCommand, whose
 * handler is set with setCode() where Laravel's command declares
 * __invoke(). Laravel's ArrayInput(['--isolated' => false]) is an input
 * without the --isolated flag, as the flag takes no value here. The cache
 * factory is the scheduling tests' array-store FakeCacheFactory.
 * Nothing is left out.
 */
final class CommandMutexTest extends TestCase {
    private CommandMutexTestCommand $command;
    private CommandMutex $commandMutex;

    public function __construct() {
        list($this->command, $this->commandMutex) = self::fixtures();
    }

    <<__Override>>
    protected function setUp(): void {
        list($this->command, $this->commandMutex) = self::fixtures();
    }

    private static function fixtures(
    ): (CommandMutexTestCommand, CommandMutex) {
        $command = new CommandMutexTestCommand();
        $commandMutex = new CacheCommandMutex(new FakeCacheFactory());

        $app = new Application(__DIR__);
        $app->instance<CommandMutex>($commandMutex);
        $command->setLaravel($app);
        return tuple($command, $commandMutex);
    }

    public async function testCanRunIsolatedCommandIfNotBlocked(
    ): Awaitable<void> {
        await $this->runCommand();

        self::assertEquals(1, $this->command->ran);
    }

    public async function testCannotRunIsolatedCommandIfBlocked(
    ): Awaitable<void> {
        await $this->commandMutex->create($this->command);

        await $this->runCommand();

        self::assertEquals(0, $this->command->ran);
    }

    public async function testCanRunCommandAgainAfterOtherCommandFinished(
    ): Awaitable<void> {
        await $this->runCommand();
        await $this->runCommand();

        self::assertEquals(2, $this->command->ran);
    }

    public async function testCanRunCommandAgainNonAutomated(
    ): Awaitable<void> {
        await $this->commandMutex->create($this->command);

        await $this->runCommand(false);

        self::assertEquals(1, $this->command->ran);
    }

    private async function runCommand(
        bool $withIsolated = true,
    ): Awaitable<void> {
        $input = CommandInput::parse(
            $withIsolated ? vec['--isolated'] : vec[],
            dict['isolated' => OptionType::FLAG],
            OutputStyle::scripted(
                new MemoryHandle(),
                new MemoryHandle(),
                new MemoryHandle(),
                false,
            ),
        );
        await $this->command->run($input, null);
    }
}

final class CommandMutexTestCommand extends Command implements Isolatable {
    public function register(\Illuminate\Console\Application $artisan): void {}

    public int $ran = 0;

    public function __construct() {
        $this->signature = 'isolated-command';
        $this->setCode(async $_ ==> {
            $this->ran++;
        });
    }
}

<<__EntryPoint>>
async function laravel_console_command_mutex_test(): Awaitable<void> {
    await (new CommandMutexTest())->run();
}
