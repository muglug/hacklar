namespace Hacklar\Test\Laravel\Foundation\Console;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Console\Kernel;

/**
 * Port of laravel/framework tests/Foundation/Console/KernelTest.php.
 *
 * Closure commands get the command (Laravel's $this) and the arguments
 * as a vec<string>.
 * Left out: the findCommand cases, as commands are closures on the
 * console application rather than lazily constructed Command objects, so
 * there is no findCommand() or container command loader; and the
 * Terminating event case, as terminate() runs the kernel's terminator
 * callback in place of dispatching an event.
 *
 * Left out by name:
 * - findCommand() and the container command loader (commands are closures on
 *   the console application):
 *   testFindCommandReturnsNullWhenTheCommandDoesNotExist,
 *   testFindCommandRetrievesTheCommand,
 *   testFindCommandDoesNotResolveOtherLazilyRegisteredCommands,
 *   testFindCommandReturnsTheSameInstanceOnSubsequentCalls.
 * - The Terminating event (terminate() runs the kernel's terminator
 *   callback): testItDispatchesTerminatingEvent.
 */
final class KernelTest extends TestCase {
    public function testClosureCommandsAreOnlyRegisteredWithTheKernelThatDefinedThem(
    ): void {
        $kernel = self::makeKernel();
        $kernel->command('kernel-test-closure-command', async ($_, $_) ==> {});

        self::assertTrue(
            C\contains_key($kernel->all(), 'kernel-test-closure-command'),
        );
        self::assertFalse(
            C\contains_key(
                self::makeKernel()->all(),
                'kernel-test-closure-command',
            ),
        );
    }

    // Added: the closure gets the command's arguments.
    public async function testClosureCommandsReceiveTheirArguments(
    ): Awaitable<void> {
        $kernel = self::makeKernel();
        $received = new \HH\Lib\Ref(vec[]);
        $kernel->command(
            'kernel-test-greet {name}',
            async ($_, $arguments) ==> {
                $received->value = $arguments;
            },
        )
            ->purpose('Greet someone');

        self::assertSame(
            0,
            await $kernel->call('kernel-test-greet', vec['Taylor']),
        );
        self::assertSame(vec['Taylor'], $received->value);
    }

    // Added: addCommands() commands are registered when Artisan is built,
    // and registerCommand() adds one to the running application.
    public function testAddedCommandsAreRegisteredWithArtisan(): void {
        $kernel = self::makeKernel()
            ->addCommands(vec[new KernelTestCommand('kernel-test-added')]);
        $kernel->registerCommand(
            new KernelTestCommand('kernel-test-registered'),
        );

        self::assertTrue(C\contains_key($kernel->all(), 'kernel-test-added'));
        self::assertTrue(
            C\contains_key($kernel->all(), 'kernel-test-registered'),
        );
    }

    private static function makeKernel(): Kernel {
        return new Kernel(() ==> new Artisan());
    }
}

final class KernelTestCommand extends \Illuminate\Console\Command {
    public function __construct(string $name) {
        $this->signature = $name;
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {});
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_kernel_test(): Awaitable<void> {
    await (new KernelTest())->run();
}
