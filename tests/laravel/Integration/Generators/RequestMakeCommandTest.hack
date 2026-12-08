namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/RequestMakeCommandTest.php.
 *
 * FormRequest takes the validated input type as a type parameter.
 */
final class RequestMakeCommandTest extends TestCase {
    public async function testItCanGenerateRequestFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:request', vec['FooRequest']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Requests;',
                'use type Illuminate\Foundation\Http\FormRequest;',
                'final class FooRequest extends FormRequest<dict<arraykey, mixed>>',
            ],
            'app/Http/Requests/FooRequest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_request_make_command_test(
): Awaitable<void> {
    await (new RequestMakeCommandTest())->run();
}
