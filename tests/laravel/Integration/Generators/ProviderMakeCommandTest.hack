namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ProviderMakeCommandTest.php.
 *
 * Providers are listed in code (withProviders()), so the assertion on
 * bootstrap/providers.php is left out; the test checks no such file is
 * written.
 */
final class ProviderMakeCommandTest extends TestCase {
    public async function testItCanGenerateServiceProviderFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:provider', vec['FooServiceProvider']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Providers;',
                'use type Illuminate\Support\ServiceProvider;',
                'final class FooServiceProvider extends ServiceProvider',
                'public function register(): void',
                'public function boot(): void',
            ],
            'app/Providers/FooServiceProvider.hack',
        );
        $this->assertFilenameNotExists('bootstrap/providers.php');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_provider_make_command_test(
): Awaitable<void> {
    await (new ProviderMakeCommandTest())->run();
}
