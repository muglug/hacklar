namespace Hacklar\Test\Laravel\Integration\Foundation\Console;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Console\ClosureCommand;
use type Illuminate\Support\ServiceProvider;

/**
 * Port of laravel/framework tests/Integration/Foundation/Console/OptimizeClearCommandTest.php.
 *
 * Hack differences: the package provider is registered on the test
 * application rather than through getPackageProviders(), and its closure
 * command is a ClosureCommand with an async callback. The registered
 * optimize commands are reset after each case, since ServiceProvider
 * keeps them statically as Laravel does.
 */
final class OptimizeClearCommandTest extends ApplicationTestCase {
    <<__Override>>
    protected function setUp(): void {
        $this->app()
            ->register(new ServiceProviderWithOptimizeClear($this->app()));
    }

    <<__Override>>
    protected function tearDown(): void {
        ServiceProvider::$optimizeCommands = dict[];
        ServiceProvider::$optimizeClearCommands = dict[];
        \Illuminate\Console\Application::forgetBootstrappers();
    }

    public async function testCanListenToOptimizingEvent(): Awaitable<void> {
        await $this->artisan('optimize:clear')
            ->assertSuccessful()
            ->expectsOutputToContain('ServiceProviderWithOptimizeClear')
            ->run();
    }

    public async function testCanExcludeCommandsByKey(): Awaitable<void> {
        await $this->artisan('optimize:clear', vec['--except=my package'])
            ->assertSuccessful()
            ->doesntExpectOutputToContain('my package')
            ->run();
    }

    public async function testCanExcludeCommandsByCommand(): Awaitable<void> {
        await $this->artisan('optimize:clear', vec['--except=my_package:clear'])
            ->assertSuccessful()
            ->doesntExpectOutputToContain('my_package:clear')
            ->run();
    }
}

final class ServiceProviderWithOptimizeClear extends ServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->commands(vec[
            new ClosureCommand('my_package:clear', async (
                $_command,
                $_arguments,
            ) ==> {}),
        ]);

        $this->optimizes(null, 'my_package:clear');
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_console_optimize_clear_command_test(
): Awaitable<void> {
    await (new OptimizeClearCommandTest())->run();
}
