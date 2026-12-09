namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Pagination\Cursor;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentCursorPaginateTest.php.
 *
 * The posts and users are the fixtures DbtCpPost and DbtCpUser over an
 * in-memory SQLite database.
 *
 * Hack-forced differences:
 * - fillAndInsert() takes the typed insert shape; an empty row is shape().
 * - cursorPaginate() has no columns argument; testCursorPaginationOnTopOfColumns
 *   selects the columns on the query instead.
 * - whereExists() takes a built subquery; the correlation to the outer
 *   users row is a raw qualified-column comparison.
 * - The posts' created_at is set as a formatted string.
 * - The joins' ON is a raw qualified-column comparison: on() compares
 *   columns of one type, and posts.user_id is nullable where users.id is
 *   not.
 *
 * Left out:
 * - testPaginationWithUnion, testPaginationWithMultipleUnionAndMultipleWhereClauses,
 *   testPaginationWithMultipleAliases, testPaginationWithMultipleAliasesAndMultipleOrders,
 *   testPaginationWithUnionAndAliasedExpressions, testPaginationWithAliasedOrderBy:
 *   cursor pagination pages a model query by its own ordered columns; a
 *   union or aliased select has no typed model columns to order by.
 * - testLatestAndOldestWithJoinFromSubquery: fromSub() and joinSub()
 *   aliases have no typed columns for select('posts.*') and latest().
 */
final class EloquentCursorPaginateTest extends TestCase {
    public async function testCursorPaginationOnTopOfColumns(
    ): Awaitable<void> {
        $db = await integration_database();
        $posts = vec[];
        for ($i = 1; $i <= 16; $i++)
            $posts[] = shape('title' => 'Title '.$i);
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        self::assertCount(
            15,
            (
                await Models\DbtCpPost::query($db)
                    ->select(#id, #title)
                    ->cursorPaginate(15)
            )->items(),
        );
    }

    public async function testPaginationWithDistinct(): Awaitable<void> {
        $db = await integration_database();
        $posts = vec[];
        for ($i = 1; $i <= 3; $i++) {
            $posts[] = shape('title' => 'Hello world');
            $posts[] = shape('title' => 'Goodbye world');
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        $query = Models\DbtCpPost::query($db)->distinct();
        self::assertCount(6, await (clone $query)->get());
        self::assertSame(6, await (clone $query)->count());
        self::assertCount(6, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithWhereClause(): Awaitable<void> {
        $db = await integration_database();
        $posts = vec[];
        for ($i = 1; $i <= 3; $i++) {
            $posts[] = shape('title' => 'Hello world', 'user_id' => null);
            $posts[] = shape('title' => 'Goodbye world', 'user_id' => 2);
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        $query = Models\DbtCpPost::query($db)->whereNull(#user_id);
        self::assertCount(3, await (clone $query)->get());
        self::assertSame(3, await (clone $query)->count());
        self::assertCount(3, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithHasClause(): Awaitable<void> {
        $db = await self::seedUsersAndPosts(3, 3);

        $query = Models\DbtCpUser::query($db)
            ->has(Models\DbtCpUserRelations::posts);
        self::assertCount(2, await (clone $query)->get());
        self::assertSame(2, await (clone $query)->count());
        self::assertCount(2, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithWhereHasClause(): Awaitable<void> {
        $db = await self::seedUsersAndPosts(3, 3);

        $query = Models\DbtCpUser::query($db)->whereHas(
            Models\DbtCpUserRelations::posts,
            $q ==> $q->where(#title, 'Howdy'),
        );
        self::assertCount(1, await (clone $query)->get());
        self::assertSame(1, await (clone $query)->count());
        self::assertCount(1, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithWhereExistsClause(
    ): Awaitable<void> {
        $db = await self::seedUsersAndPosts(3, 3);

        $query =
            Models\DbtCpUser::query($db)->whereExists(self::postsOfUser($db));
        self::assertCount(2, await (clone $query)->get());
        self::assertSame(2, await (clone $query)->count());
        self::assertCount(2, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithMultipleWhereClauses(
    ): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtCpUser::query($db)
            ->fillAndInsert(vec[shape(), shape(), shape(), shape()]);
        $posts = vec[];
        for ($i = 1; $i <= 4; $i++) {
            $posts[] = shape('title' => 'Hello world', 'user_id' => null);
            $posts[] = shape('title' => 'Goodbye world', 'user_id' => 2);
            $posts[] = shape('title' => 'Howdy', 'user_id' => 3);
            $posts[] = shape('title' => 'Howdy', 'user_id' => 4);
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        $query = Models\DbtCpUser::query($db)
            ->whereExists(self::postsOfUser($db))
            ->whereHas(
                Models\DbtCpUserRelations::posts,
                $q ==> $q->where(#title, 'Howdy'),
            )
            ->where(#id, 5, \Hacklar\Comparison::LT)
            ->orderBy(#id);
        $clonedQuery = clone $query;
        $anotherQuery = clone $query;

        self::assertCount(2, await (clone $query)->get());
        self::assertSame(2, await (clone $query)->count());
        self::assertCount(2, (await $query->cursorPaginate())->items());
        self::assertCount(1, (await $clonedQuery->cursorPaginate(1))->items());
        self::assertCount(
            1,
            (
                await $anotherQuery->cursorPaginate(
                    5,
                    'cursor',
                    new Cursor(dict['id' => 3]),
                )
            )->items(),
        );
    }

    public async function testPaginationWithDistinctColumnsAndSelect(
    ): Awaitable<void> {
        $db = await integration_database();
        $posts = vec[];
        for ($i = 1; $i <= 3; $i++) {
            $posts[] = shape('title' => 'Hello world');
            $posts[] = shape('title' => 'Goodbye world');
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        $query = Models\DbtCpPost::query($db)
            ->orderBy(#title)
            ->distinct(#title)
            ->select(#title);
        self::assertCount(2, await (clone $query)->get());
        self::assertSame(2, await (clone $query)->count());
        self::assertCount(2, (await $query->cursorPaginate())->items());
    }

    public async function testPaginationWithDistinctColumnsAndSelectAndJoin(
    ): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtCpUser::query($db)
            ->fillAndInsert(vec[shape(), shape(), shape(), shape(), shape()]);
        $users = await Models\DbtCpUser::query($db)->get();
        $posts = vec[];
        for ($i = 1; $i <= 5; $i++) {
            for ($j = 1; $j <= 10; $j++) {
                $posts[] = shape(
                    'title' => 'Title '.$i,
                    'user_id' => $users[$i - 1]->id,
                );
            }
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);

        $query = Models\DbtCpUser::query($db)
            ->join(
                Models\DbtCpPost::query($db)->getQuery(),
                $join ==> $join->whereRaw(self::postOwner()),
            )
            ->distinct(#id);
        self::assertCount(5, await (clone $query)->get());
        self::assertSame(5, await (clone $query)->count());
        self::assertCount(5, (await $query->cursorPaginate())->items());
    }

    public async function testLatestAndOldestPaginationWithJoin(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtCpUser::create(shape('name' => 'Taylor'), $db);
        for ($i = 1; $i <= 3; $i++) {
            await Models\DbtCpPost::create(
                shape(
                    'title' => 'Title '.$i,
                    'user_id' => $user->id,
                    'created_at' => '2026-01-01 00:0'.$i.':00',
                ),
                $db,
            );
        }
        $query = () ==> Models\DbtCpPost::query($db)->join(
            Models\DbtCpUser::query($db)->getQuery(),
            $join ==> $join->whereRaw(self::postOwner()),
        );

        $firstPage = await $query()->latest()->cursorPaginate(2);
        $secondPage = await $query()->latest()
            ->cursorPaginate(2, 'cursor', $firstPage->nextCursor());
        self::assertSame(vec['Title 3', 'Title 2'], self::titles($firstPage));
        self::assertSame(vec['Title 1'], self::titles($secondPage));

        $firstPage = await $query()->oldest()->cursorPaginate(2);
        $secondPage = await $query()->oldest()
            ->cursorPaginate(2, 'cursor', $firstPage->nextCursor());
        self::assertSame(vec['Title 1', 'Title 2'], self::titles($firstPage));
        self::assertSame(vec['Title 3'], self::titles($secondPage));
    }

    private static function titles(
        \Illuminate\Pagination\CursorPaginator<Models\DbtCpPost> $page,
    ): vec<?string> {
        return Vec\map($page->items(), $post ==> $post->title);
    }

    private static function postOwner(): \Hacklar\Sql {
        return \Hacklar\Sql::column('dbt_cp_posts', 'user_id')
            ->then(\Hacklar\Sql::raw(' = '))
            ->then(\Hacklar\Sql::column('dbt_cp_users', 'id'));
    }

    private static function postsOfUser(
        Connection $db,
    ): \Illuminate\Database\Query\Builder<Models\DbtCpPostFields> {
        return Models\DbtCpPost::query($db)->getQuery()
            ->selectRaw(\Hacklar\Sql::raw('1'))
            ->whereRaw(self::postOwner());
    }

    private static async function seedUsersAndPosts(
        int $users,
        int $rounds,
    ): Awaitable<Connection> {
        $db = await integration_database();
        $rows = vec[];
        for ($i = 0; $i < $users; $i++)
            $rows[] = shape();
        await Models\DbtCpUser::query($db)->fillAndInsert($rows);
        $posts = vec[];
        for ($i = 1; $i <= $rounds; $i++) {
            $posts[] = shape('title' => 'Hello world', 'user_id' => null);
            $posts[] = shape('title' => 'Goodbye world', 'user_id' => 2);
            $posts[] = shape('title' => 'Howdy', 'user_id' => 3);
        }
        await Models\DbtCpPost::query($db)->fillAndInsert($posts);
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_cursor_paginate_test(
): Awaitable<void> {
    await (new EloquentCursorPaginateTest())->run();
}
