namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Contracts\Support\Jsonable;
use type Illuminate\Http\JsonResponse;

/**
 * Port of laravel/framework tests/Integration/Http/JsonResponseTest.php.
 *
 * PHPUnit's assertJson() on a string is a json_decode() into an array.
 */
final class JsonResponseTest extends ApplicationTestCase {
    public async function testResponseWithInvalidJsonThrowsException(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get(
                '/response',
                async $_ ==>
                    new JsonResponse(new JsonResponseTestMalformedJson()),
            );

        $this->withoutExceptionHandling();

        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $this->get('/response'),
            'Malformed UTF-8 characters, possibly incorrectly encoded',
        );
    }

    public function testResponseSetDataPassesWithPriorJsonErrors(): void {
        $response = new JsonResponse();

        // Trigger json_last_error() to have a non-zero value...
        \json_encode(dict['a' => \acos(2.0)]);

        $response->setData(new JsonResponseTestEmptyJsonable());

        self::assertIsArray(\json_decode($response->getContent(), true));
    }
}

final class JsonResponseTestMalformedJson implements \JsonSerializable {
    public function jsonSerialize(): string {
        return "\xB1\x31";
    }
}

final class JsonResponseTestEmptyJsonable implements Jsonable {
    public function toJson(int $options = 0): string {
        return '{}';
    }
}

<<__EntryPoint>>
async function laravel_integration_http_json_response_test(): Awaitable<void> {
    await (new JsonResponseTest())->run();
}
