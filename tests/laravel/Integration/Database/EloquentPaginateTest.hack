namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPaginateTest.php.
 *
 * The posts and users tables become the fixtures DbtPaginatePost and
 * DbtPaginateUser over an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - paginate() takes no column list; testPaginationOnTopOfColumns selects
 *   the columns first.
 * - user_id defaults to 0 instead of NULL: join columns share one type.
 * - distinct() takes column labels, and select('users.*') on the joined
 *   query is the model's own default selection.
 */
final class EloquentPaginateTest extends TestCase {
    public async function testPaginationOnTopOfColumns(): Awaitable<void> {
        $db = await integration_database();
        for ($i = 1; $i <= 50; $i++) {
            await Models\DbtPaginatePost::create(
                shape('title' => 'Title '.$i),
                $db,
            );
        }

        self::assertCount(
            15,
            await Models\DbtPaginatePost::query($db)
                ->select(#id, #title)
                ->paginate(15),
        );
    }

    public async function testPaginationWithDistinct(): Awaitable<void> {
        $db = await self::seedTitles();
        $query = () ==> Models\DbtPaginatePost::query($db)->distinct();

        self::assertCount(6, await $query()->get());
        self::assertSame(6, await $query()->count());
        self::assertSame(6, (await $query()->paginate())->total());
    }

    public async function testPaginationWithDistinctAndSelect(
    ): Awaitable<void> {
        // This is the 'broken' behaviour, but this test is added to show
        // backwards compatibility.
        $db = await self::seedTitles();
        $query = () ==> Models\DbtPaginatePost::query($db)
            ->distinct()
            ->select(#title);

        self::assertCount(2, await $query()->get());
        self::assertSame(6, await $query()->count());
        self::assertSame(6, (await $query()->paginate())->total());
    }

    public async function testPaginationWithDistinctColumnsAndSelect(
    ): Awaitable<void> {
        $db = await self::seedTitles();
        $query = () ==> Models\DbtPaginatePost::query($db)
            ->distinct(#title)
            ->select(#title);

        self::assertCount(2, await $query()->get());
        self::assertSame(2, await $query()->count());
        self::assertSame(2, (await $query()->paginate())->total());
    }

    public async function testPaginationWithDistinctColumnsAndSelectAndJoin(
    ): Awaitable<void> {
        $db = await integration_database();
        for ($i = 1; $i <= 5; $i++) {
            $user = await Models\DbtPaginateUser::create(shape(), $db);
            for ($j = 1; $j <= 10; $j++) {
                await Models\DbtPaginatePost::create(
                    shape('title' => 'Title '.$i, 'user_id' => $user->id),
                    $db,
                );
            }
        }

        $query = () ==> Models\DbtPaginateUser::query($db)
            ->join(
                Models\DbtPaginatePost::query($db),
                $join ==> $join->on(#id, #user_id),
            )
            ->distinct(#id);

        self::assertCount(5, await $query()->get());
        self::assertSame(5, await $query()->count());
        self::assertSame(5, (await $query()->paginate())->total());
    }

    private static async function seedTitles(): Awaitable<Connection> {
        $db = await integration_database();
        for ($i = 1; $i <= 3; $i++) {
            await Models\DbtPaginatePost::create(
                shape('title' => 'Hello world'),
                $db,
            );
            await Models\DbtPaginatePost::create(
                shape('title' => 'Goodbye world'),
                $db,
            );
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_paginate_test(): Awaitable<void> {
    await (new EloquentPaginateTest())->run();
}
