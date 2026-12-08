namespace Hacklar\Test\Laravel\Http;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};
use type Illuminate\Http\JsonResponse;

/**
 * Port of laravel/framework tests/Http/HttpJsonResponseTest.php.
 *
 * getData() decodes JSON objects into dicts, as Hack has no stdClass
 * property access, so $response->getData()->foo is read as
 * $response->getData()['foo'] and the stdClass instance checks are
 * dict checks. The stdClass data set is a dict.
 *
 * Left out from jsonErrorDataProvider: the recursive-object row, as Hack
 * objects have no dynamic properties to build the cycle from, and the
 * resource row, as HHVM's json_encode writes a resource as {} without an
 * error.
 */
final class HttpJsonResponseTest extends TestCase {
    <<DataProvider('setAndRetrieveDataProvider')>>
    public function testSetAndRetrieveData(mixed $data): void {
        $response = new JsonResponse($data);

        $decoded = $response->getData();
        self::assertTrue($decoded is dict<_, _>);
        self::assertSame('bar', idx(($decoded as dict<_, _>), 'foo'));
    }

    public function setAndRetrieveDataProvider(): dict<string, vec<mixed>> {
        return dict[
            'Jsonable data' => vec[new JsonResponseTestJsonableObject()],
            'JsonSerializable data' =>
                vec[new JsonResponseTestJsonSerializeObject()],
            'Arrayable data' => vec[new JsonResponseTestArrayableObject()],
            'Array data' => vec[dict['foo' => 'bar']],
        ];
    }

    public function testGetOriginalContent(): void {
        $response = new JsonResponse(new JsonResponseTestArrayableObject());
        self::assertInstanceOf(
            JsonResponseTestArrayableObject::class,
            $response->getOriginalContent(),
        );

        $response = new JsonResponse();
        $response->setData(new JsonResponseTestArrayableObject());
        self::assertInstanceOf(
            JsonResponseTestArrayableObject::class,
            $response->getOriginalContent(),
        );
    }

    public function testSetAndRetrieveOptions(): void {
        $response = new JsonResponse(dict['foo' => 'bar']);
        $response->setEncodingOptions(\JSON_PRETTY_PRINT);
        self::assertSame(\JSON_PRETTY_PRINT, $response->getEncodingOptions());
    }

    public function testSetAndRetrieveDefaultOptions(): void {
        $response = new JsonResponse(dict['foo' => 'bar']);
        self::assertSame(0, $response->getEncodingOptions());
    }

    public function testSetAndRetrieveStatusCode(): void {
        $response = new JsonResponse(dict['foo' => 'bar'], 404);
        self::assertSame(404, $response->getStatusCode());

        $response = new JsonResponse(dict['foo' => 'bar']);
        $response->setStatusCode(404);
        self::assertSame(404, $response->getStatusCode());
    }

    <<DataProvider('jsonErrorDataProvider')>>
    public function testInvalidArgumentExceptionOnJsonError(mixed $data): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> new JsonResponse(dict['data' => $data]),
        );
    }

    <<DataProvider('jsonErrorDataProvider')>>
    public function testGracefullyHandledSomeJsonErrorsWithPartialOutputOnError(
        mixed $data,
    ): void {
        $response = new JsonResponse(
            dict['data' => $data],
            200,
            dict[],
            \JSON_PARTIAL_OUTPUT_ON_ERROR,
        );
        self::assertSame(200, $response->getStatusCode());
    }

    public function jsonErrorDataProvider(): vec<vec<mixed>> {
        // NAN or INF can't be encoded
        $nan = \NAN;

        return vec[
            vec[$nan],
        ];
    }

    public function testFromJsonString(): void {
        $json_string = '{"foo":"bar"}';
        $response = JsonResponse::fromJsonString($json_string);

        self::assertSame(
            'bar',
            idx(($response->getData() as dict<_, _>), 'foo'),
        );
    }
}

final class JsonResponseTestJsonableObject implements Jsonable {
    public function toJson(int $_options = 0): string {
        return '{"foo":"bar"}';
    }
}

final class JsonResponseTestJsonSerializeObject implements \JsonSerializable {
    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

final class JsonResponseTestArrayableObject
    implements Arrayable<string, string> {
    public function toArray(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

<<__EntryPoint>>
async function laravel_http_http_json_response_test(): Awaitable<void> {
    await (new HttpJsonResponseTest())->run();
}
