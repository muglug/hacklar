namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Attributes\{
    UseResource,
    UseResourceCollection,
};
use type Illuminate\Database\Eloquent\Collection;
use type Illuminate\Http\Resources\Json\{
    AnonymousResourceCollection,
    JsonResource,
    ResourceCollection,
};

/**
 * Port of laravel/framework
 * tests/Database/DatabaseEloquentResourceCollectionTest.php.
 *
 * The fixture models extend the generated DbtNsUser; toResourceCollection()
 * takes the resource as a class pointer.
 *
 * Left out:
 * - testItCanGuessResourceWhenNotProvided: it class_alias()es a resource
 *   into the guessed name, and Hack cannot construct a class from a
 *   guessed name; without a UseResource or UseResourceCollection attribute
 *   the resource class must be given.
 */
final class DatabaseEloquentResourceCollectionTest extends TestCase {
    private static async function db(): Awaitable<Connection> {
        return await SQLiteConnector::open(':memory:');
    }

    public async function testItCanTransformToExplicitResource(
    ): Awaitable<void> {
        $collection = new Collection(vec[
            new ResourceCollectionTestModel(await self::db()),
        ]);
        $resource = $collection->toResourceCollection(
            ResourceCollectionTestResource::class,
        );
        self::assertInstanceOf(JsonResource::class, $resource);
    }

    public async function testItThrowsExceptionWhenResourceCannotBeFound(
    ): Awaitable<void> {
        $collection = new Collection(vec[
            new ResourceCollectionTestModel(await self::db()),
        ]);
        self::assertThrows(
            \LogicException::class,
            () ==> $collection->toResourceCollection(),
            'Failed to find resource class for model ['.
            nameof ResourceCollectionTestModel.
            '].',
        );
    }

    public async function testItCanTransformToResourceViaUseResourceAttribute(
    ): Awaitable<void> {
        $collection = new Collection(vec[
            new ResourceTestModelWithUseResourceCollectionAttribute(
                await self::db(),
            ),
        ]);
        $resource = $collection->toResourceCollection();
        self::assertInstanceOf(
            ResourceTestJsonResourceCollection::class,
            $resource,
        );
    }

    public async function testItCanTransformToResourceViaUseResourceCollectionAttribute(
    ): Awaitable<void> {
        $collection = new Collection(vec[
            new ResourceTestModelWithUseResourceAttributeForCollection(
                await self::db(),
            ),
        ]);
        $resource = $collection->toResourceCollection();
        self::assertInstanceOf(AnonymousResourceCollection::class, $resource);
        self::assertInstanceOf(
            ResourceCollectionTestJsonResource::class,
            $resource->collection?->first(),
        );
    }

    public async function testItCanGuessResourceForCollectionWithoutZeroKey(
    ): Awaitable<void> {
        $db = await self::db();
        $first =
            new ResourceTestModelWithUseResourceAttributeForCollection($db);
        $second =
            new ResourceTestModelWithUseResourceAttributeForCollection($db);

        $filtered = (new Collection(vec[$first, $second]))
            ->filter(($model, $_) ==> $model === $second);
        $resource = $filtered->toResourceCollection();
        self::assertInstanceOf(AnonymousResourceCollection::class, $resource);
        self::assertCount(1, $resource->collection ?? vec[]);

        $keyed = (new Collection(vec[$first, $second]))
            ->keyBy(($model, $_) ==> (string)\spl_object_hash($model));
        $resource = $keyed->toResourceCollection();
        self::assertInstanceOf(AnonymousResourceCollection::class, $resource);
        self::assertCount(2, $resource->collection ?? vec[]);
    }
}

final class ResourceCollectionTestResource extends JsonResource {}

final class ResourceCollectionTestJsonResource extends JsonResource {}

final class ResourceTestJsonResourceCollection extends ResourceCollection {}

final class ResourceCollectionTestModel extends Models\DbtNsUser {}

<<UseResourceCollection(ResourceTestJsonResourceCollection::class)>>
final class ResourceTestModelWithUseResourceCollectionAttribute
    extends Models\DbtNsUser {}

<<UseResource(ResourceCollectionTestJsonResource::class)>>
final class ResourceTestModelWithUseResourceAttributeForCollection
    extends Models\DbtNsUser {}

<<__EntryPoint>>
async function laravel_database_eloquent_resource_collection_test(
): Awaitable<void> {
    await (new DatabaseEloquentResourceCollectionTest())->run();
}
