namespace Hacklar\Test\Laravel\Foundation\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Console\Kernel;

/**
 * Port of laravel/framework tests/Foundation/Console/KernelTest.php.
 *
 * Closure commands get the arguments as a vec<string>.
 * Left out: the findCommand cases, as commands are closures on the
 * console application rather than lazily constructed Command objects, so
 * there is no findCommand() or container command loader; and the
 * Terminating event case, as terminate() runs the kernel's terminator
 * callback in place of dispatching an event.
 */
final class KernelTest extends TestCase {
    public function testClosureCommandsAreOnlyRegisteredWithTheKernelThatDefinedThem(
    ): void {
        $kernel = self::makeKernel();
        $kernel->command('kernel-test-closure-command', async $_ ==> {});

        self::assertTrue(
            $kernel->getArtisan()->has('kernel-test-closure-command'),
        );
        self::assertFalse(
            self::makeKernel()->getArtisan()
                ->has('kernel-test-closure-command'),
        );
    }

    // Added: the closure gets the command's arguments.
    public async function testClosureCommandsReceiveTheirArguments(
    ): Awaitable<void> {
        $kernel = self::makeKernel();
        $received = new \HH\Lib\Ref(vec[]);
        $kernel->command(
            'kernel-test-greet {name}',
            async $arguments ==> {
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

    private static function makeKernel(): Kernel {
        return new Kernel(() ==> new Artisan());
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_kernel_test(): Awaitable<void> {
    await (new KernelTest())->run();
}
