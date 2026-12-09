namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentHasOneIsTest.php.
 *
 * The post and attachment become the fixture RelUser and its hasOne
 * RelContract over an in-memory SQLite database. is() takes the related
 * model type, so the candidate is a RelContract or null.
 *
 * Left out:
 * - testChildIsNotModelWithAnotherConnection: setConnection() resolves the named
 *   connection, and these tests have no connection resolver.
 * - testChildIsNotModelWithAnotherTable: generated models fix their table.
 * - testNullChildIsNotModel uses a zero foreign key: the fixture column is
 *   NOT NULL, and an empty key never matches, as in Laravel.
 */
final class EloquentHasOneIsTest extends TestCase {
    public async function testChildIsNotNull(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\RelUser::query($db)->firstOrFail();

        self::assertFalse($parent->contract()->is(null));
        self::assertTrue($parent->contract()->isNot(null));
    }

    public async function testChildIsModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\RelUser::query($db)->firstOrFail();
        $child = await Models\RelContract::query($db)->firstOrFail();

        self::assertTrue($parent->contract()->is($child));
        self::assertFalse($parent->contract()->isNot($child));
    }

    public async function testChildIsNotAnotherModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\RelUser::query($db)->firstOrFail();
        $child = new Models\RelContract(
            $db,
            shape('id' => 2, 'user_id' => 2, 'title' => 'Other'),
        );

        self::assertFalse($parent->contract()->is($child));
        self::assertTrue($parent->contract()->isNot($child));
    }

    public async function testNullChildIsNotModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\RelUser::query($db)->firstOrFail();
        $child = await Models\RelContract::query($db)->firstOrFail();
        $child->user_id = 0;

        self::assertFalse($parent->contract()->is($child));
        self::assertTrue($parent->contract()->isNot($child));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await relation_database();
        $user = await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'taylor@laravel.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        await $user->contract()->create(shape('id' => 1, 'title' => 'A'));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_has_one_is_test(): Awaitable<void> {
    await (new EloquentHasOneIsTest())->run();
}
