namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentCollectionFreshTest.php.
 *
 * The users table becomes the fixture DbtFreshUser over an in-memory SQLite
 * database. User::all() returns a vec, so the test wraps it in an Eloquent
 * collection.
 */
final class EloquentCollectionFreshTest extends TestCase {
    public async function testEloquentCollectionFresh(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtFreshUser::insertMany(
            vec[
                shape('email' => 'laravel@framework.com'),
                shape('email' => 'laravel@laravel.com'),
            ],
            $db,
        );

        $collection = new EloquentCollection(
            await Models\DbtFreshUser::query($db)->get(),
        );

        await $collection->firstOrFail()->delete();

        $freshCollection = await $collection->fresh();

        self::assertCount(1, $freshCollection);
        self::assertInstanceOf(EloquentCollection::class, $freshCollection);
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_collection_fresh_test(
): Awaitable<void> {
    await (new EloquentCollectionFreshTest())->run();
}
