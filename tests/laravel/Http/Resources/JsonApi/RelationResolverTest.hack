namespace Hacklar\Test\Laravel\Http\Resources\JsonApi;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures\UserResource
;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;
use type Illuminate\Http\Resources\JsonApi\RelationResolver;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Http/Resources/JsonApi/RelationResolverTest.php.
 *
 * The test model and resource are the JSON:API fixtures DbtJaUser and
 * UserResource; generated models take a database executor, here the
 * in-memory SQLite fixture database. Callbacks take the resource, as the
 * resolver passes it.
 */
final class RelationResolverTest extends TestCase {
    public async function testResolvesClosureReturningResourceCollection(
    ): Awaitable<void> {
        $first = await self::model(1);
        $second = await self::model(2);
        $resolver = new RelationResolver(
            'comments',
            $_ ==> UserResource::collection(vec[$first, $second]),
        );

        $resolved = $resolver->handle(await self::model(3));

        self::assertInstanceOf(EloquentCollection::class, $resolved);
        self::assertSame(
            vec[$first, $second],
            vec(($resolved as EloquentCollection<_>)->all()),
        );
        self::assertSame(UserResource::class, $resolver->resourceClass());
    }

    public async function testResolvesClosureReturningSingleResource(
    ): Awaitable<void> {
        $model = await self::model(1);
        $resolver =
            new RelationResolver('author', $_ ==> new UserResource($model));

        self::assertSame($model, $resolver->handle(await self::model(2)));
        self::assertSame(UserResource::class, $resolver->resourceClass());
    }

    public async function testResolvesClosureReturningRawModels(
    ): Awaitable<void> {
        $model = await self::model(1);
        $resolver = new RelationResolver(
            'comments',
            $_ ==> new EloquentCollection(vec[$model]),
        );

        $resolved = $resolver->handle(await self::model(2));

        self::assertInstanceOf(EloquentCollection::class, $resolved);
        self::assertSame(
            vec[$model],
            vec(($resolved as EloquentCollection<_>)->all()),
        );
        self::assertNull($resolver->resourceClass());
    }

    public async function testResolvesClosureReturningNull(): Awaitable<void> {
        $resolver = new RelationResolver('author', $_ ==> null);

        self::assertNull($resolver->handle(await self::model(1)));
        self::assertNull($resolver->resourceClass());
    }

    private static async function model(int $id): Awaitable<Models\DbtJaUser> {
        return new Models\DbtJaUser(
            await integration_database(),
            shape('id' => $id, 'name' => 'n', 'email' => 'e'),
        );
    }
}

<<__EntryPoint>>
async function laravel_http_resources_json_api_relation_resolver_test(
): Awaitable<void> {
    await (new RelationResolverTest())->run();
}
