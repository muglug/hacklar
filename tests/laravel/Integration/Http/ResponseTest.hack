namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\Response;

/**
 * Port of laravel/framework tests/Integration/Http/ResponseTest.php.
 */
final class ResponseTest extends ApplicationTestCase {
    public async function testResponseWithInvalidJsonThrowsException(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                '/response',
                async $_ ==> (new Response())->setContent(
                    new ResponseTestMalformedJson(),
                ),
            );

        $this->withoutExceptionHandling();

        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $this->get('/response'),
            'Malformed UTF-8 characters, possibly incorrectly encoded',
        );
    }
}

final class ResponseTestMalformedJson implements \JsonSerializable {
    public function jsonSerialize(): string {
        return "\xB1\x31";
    }
}

<<__EntryPoint>>
async function laravel_integration_http_response_test(): Awaitable<void> {
    await (new ResponseTest())->run();
}
