namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/JobMiddlewareMakeCommandTest.php.
 */
final class JobMiddlewareMakeCommandTest extends TestCase {
    public async function testItCanGenerateJobFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:job-middleware', vec['Foo']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Jobs\Middleware;',
                'final class Foo',
            ],
            'app/Jobs/Middleware/Foo.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/Jobs/Middleware/FooTest.hack',
        );
    }

    public async function testItCanGenerateJobFileWithTest(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:job-middleware', vec['Foo', '--test']),
        );

        $this->assertFilenameExists('app/Jobs/Middleware/Foo.hack');
        $this->assertFilenameExists(
            'tests/Feature/Jobs/Middleware/FooTest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_job_middleware_make_command_test(
): Awaitable<void> {
    await (new JobMiddlewareMakeCommandTest())->run();
}
