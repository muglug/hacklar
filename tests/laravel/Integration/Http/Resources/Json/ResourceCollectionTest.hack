namespace Hacklar\Test\Laravel\Integration\Http\Resources\Json;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Hacklar\Test\Laravel\Integration\Http\Fixtures\Post;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\Json\ResourceCollection;
use type Illuminate\Support\{Collection, Fluent};

/**
 * Port of laravel/framework
 * tests/Integration/Http/Resources/Json/ResourceCollectionTest.php.
 *
 * The provider is an instance method, as this port's TestCase requires,
 * and the list of collected values is a vec. The third row's arrayable
 * value is the fixture Post, since Hack's Fluent is not Arrayable.
 * Left out: the row of forceFilled Foundation\Auth\User models, which
 * have no Hack counterpart without a table.
 */
final class ResourceCollectionTest extends TestCase {
    <<DataProvider('toArrayDataProvider')>>
    public function testItCanReturnToArray(
        ResourceCollection $collection,
        mixed $expected,
    ): void {
        $request = new Request('GET', '/');

        self::assertSame($expected, $collection->toArray($request));
    }

    public function toArrayDataProvider(): vec<vec<mixed>> {
        return vec[
            vec[
                new ResourceCollection(vec[
                    new Fluent(dict['id' => 1]),
                    new Fluent(dict['id' => 2]),
                    new Fluent(dict['id' => 3]),
                ]),
                vec[dict['id' => 1], dict['id' => 2], dict['id' => 3]],
            ],
            vec[
                new ListAndTotalCollection(
                    dict['list' => new Post(shape('id' => 1)), 'total' => 1],
                ),
                dict['list' => dict['id' => 1], 'total' => 1],
            ],
        ];
    }
}

final class ListAndTotalCollection extends ResourceCollection {
    <<__Override>>
    public function toArray(Request $_request): mixed {
        $resource = $this->resource;
        invariant(
            $resource is Collection<_, _>,
            'The resource is a collection',
        );
        return $resource->toArray();
    }
}

<<__EntryPoint>>
async function laravel_integration_http_resources_json_resource_collection_test(
): Awaitable<void> {
    await (new ResourceCollectionTest())->run();
}
