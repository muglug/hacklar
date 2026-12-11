namespace Hacklar\Test\Laravel\Integration\Foundation\Configuration;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\Kernel as ConsoleKernel;

/**
 * Port of laravel/framework
 * tests/Integration/Foundation/Configuration/WithCommandRoutingTest.php.
 *
 * Laravel's withRouting(commands:) names a routes/console.php file; a Hack
 * command route is a loader closure over the console application, so the
 * fixture file is the loader below.
 *
 * Left out:
 * testResolvingTheConsoleKernelInAClonedApplicationDoesNotRetainItOnTheBaseApplication
 * (reads the booted callbacks by reflection and swaps the facade
 * application of an Octane-style clone).
 */
final class WithCommandRoutingTest extends TestCase {
    public function testCommandRoutesAreLoaded(): void {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withRouting(
                null,
                shape('commands' => with_command_routing_console()),
            )
            ->create();

        self::assertArrayHasKey(
            'test:inspire',
            $app->get<ConsoleKernel>()->all(),
        );
    }
}

// The routes/console.php fixture.
function with_command_routing_console(): (function(
    Artisan,
    \Illuminate\Container\Container,
): void) {
    return ($artisan, $_container) ==> {
        $artisan->command('test:inspire', 0, 0, async $_ ==> {});
    };
}

<<__EntryPoint>>
async function laravel_integration_foundation_configuration_with_command_routing_test(
): Awaitable<void> {
    await (new WithCommandRoutingTest())->run();
}
