namespace Hacklar\Test\Laravel\Integration\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\{
    Application,
    Command,
    CommandInput,
    ManuallyFailedException,
};

final class CommandManualFailTestCommand extends Command {
    public function __construct() {}

    <<__Override>>
    public function register(Application $_artisan): void {}
}

final class CommandManualFailTestFailingCommandStub extends Command {
    public function __construct() {
        $this->signature = 'app:fail';
    }

    <<__Override>>
    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {
            $this->triggerFailure();
        });
    }

    protected function triggerFailure(): noreturn {
        $this->fail('Whoops!');
    }
}

/**
 * Port of laravel/framework tests/Integration/Console/CommandManualFailTest.php.
 *
 * The failing command is resolved into a console application and called;
 * call() returns its exit status, 1 for a failure, where Laravel asserts
 * $this->artisan()->assertFailed(). A plain Command subclass stands in for
 * new Command, which Hack cannot construct as Command is abstract.
 *
 * Left out:
 * - testThrowsTheOriginalThrowableInstance: Laravel's fail() takes a
 *   Throwable|string|null union; Hack's takes ?string, and a command throws
 *   its own throwable.
 */
final class CommandManualFailTest extends TestCase {
    public async function testFailArtisanCommandManually(): Awaitable<void> {
        $artisan = new Application();
        $artisan->resolveCommands(vec[
            new CommandManualFailTestFailingCommandStub(),
        ]);

        self::assertSame(1, await $artisan->call('app:fail'));
        self::assertStringContainsString('Whoops!', $artisan->output());
    }

    public function testCreatesAnExceptionFromString(): void {
        $command = new CommandManualFailTestCommand();
        try {
            $command->fail('Whoops!');
        } catch (ManuallyFailedException $e) {
            self::assertSame('Whoops!', $e->getMessage());
        }
    }

    public function testCreatesAnExceptionFromNull(): void {
        $command = new CommandManualFailTestCommand();
        try {
            $command->fail();
        } catch (ManuallyFailedException $e) {
            self::assertSame('Command failed manually.', $e->getMessage());
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_console_command_manual_fail_test(
): Awaitable<void> {
    await (new CommandManualFailTest())->run();
}
