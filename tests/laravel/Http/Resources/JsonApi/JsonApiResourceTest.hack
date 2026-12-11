namespace Hacklar\Test\Laravel\Http\Resources\JsonApi;

use type HackCompat\Http\Resources\JsonApi\GenericJsonApiResource;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Resources\Json\JsonResource;
use type Illuminate\Http\Resources\JsonApi\JsonApiResource;

/**
 * Port of laravel/framework tests/Http/Resources/JsonApi/JsonApiResourceTest.php.
 *
 * JsonApiResource does not redeclare the static $wrap (Hack warns on a
 * redeclared static), so testResponseWrapperIsHardCodedToData checks the
 * wrapper() the response reads, which stays "data" after
 * JsonResource::wrap(). JsonApiResource is abstract (it declares the
 * TResource type constant), so `new JsonApiResource` is HackCompat's
 * GenericJsonApiResource.
 */
final class JsonApiResourceTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        JsonResource::flushState();
        JsonApiResource::flushState();
    }

    public function testResponseWrapperIsHardCodedToData(): void {
        JsonResource::wrap('laravel');

        self::assertSame('data', (new GenericJsonApiResource(null))->wrapper());
    }

    public function testUnableToSetWrapper(): void {
        self::assertThrows(
            \BadMethodCallException::class,
            () ==> JsonApiResource::wrap('laravel'),
            'Using Illuminate\Http\Resources\JsonApi\JsonApiResource::wrap() method is not allowed.',
        );
    }

    public function testUnableToUnsetWrapper(): void {
        self::assertThrows(
            \BadMethodCallException::class,
            () ==> JsonApiResource::withoutWrapping(),
            'Using Illuminate\Http\Resources\JsonApi\JsonApiResource::withoutWrapping() method is not allowed.',
        );
    }

    public function testFlushStateResetsMaxRelationshipDepthToDefault(): void {
        self::assertSame(5, JsonApiResource::$maxRelationshipDepth);

        JsonApiResource::maxRelationshipDepth(10);
        self::assertSame(10, JsonApiResource::$maxRelationshipDepth);

        JsonApiResource::flushState();
        self::assertSame(5, JsonApiResource::$maxRelationshipDepth);
    }
}

<<__EntryPoint>>
async function laravel_http_resources_json_api_resource_test(
): Awaitable<void> {
    await (new JsonApiResourceTest())->run();
}
