namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/MiddlewareMakeCommandTest.php.
 *
 * Route middleware takes a HackCompat\Handler as the next handler where
 * Laravel's takes a Closure, and returns Awaitable<Response>.
 */
final class MiddlewareMakeCommandTest extends TestCase {
    public async function testItCanGenerateMiddlewareFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:middleware', vec['Foo']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Middleware;',
                'use type HackCompat\Handler;',
                'use type Illuminate\Http\{Request, Response};',
                'final class Foo',
                'public async function handle(',
                'Request $request,',
                'Handler $next,',
                'return await $next($request);',
            ],
            'app/Http/Middleware/Foo.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/Http/Middleware/FooTest.hack',
        );
    }

    public async function testItCanGenerateMiddlewareFileWithTests(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:middleware', vec['Foo', '--test']),
        );

        $this->assertFilenameExists('app/Http/Middleware/Foo.hack');
        $this->assertFilenameExists(
            'tests/Feature/Http/Middleware/FooTest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_middleware_make_command_test(
): Awaitable<void> {
    await (new MiddlewareMakeCommandTest())->run();
}
