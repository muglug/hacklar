namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\{Comparison, Dialect, Executor, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Database\Aggregate;

/**
 * Port of the select and from cases of laravel/framework
 * tests/Integration/Database/QueryBuilderTest.php, with added cases for the
 * joins, unions, aggregates, inserts and updateOrInsert() the typed builder
 * gained alongside them.
 *
 * Hack-forced differences:
 * - Laravel queries a posts table through DB::table(); the typed builder
 *   runs on the generated users and posts models, so rows come back as
 *   models whose attributes are the selected columns.
 * - select() with a subquery under a string key becomes selectSub(), and
 *   DB::table() with an alias or a subquery becomes from() and fromSub().
 * - The tables are temporary. MySQL cannot open a temporary table twice in
 *   one statement, so self-referencing cases run on SQLite only.
 *
 * Left out:
 * - The where, date, pagination, chunk, pluck, sole, increment and
 *   fetchUsing cases, which cover methods ported elsewhere or not yet.
 */
final class QueryBuilderTest extends TestCase {
    public async function testSelect(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\Users::query($db)->select(#id, #name)->first();
        self::assertEquals(
            dict['id' => 1, 'name' => 'Ada'],
            $user?->getAttributes(),
        );
        $user = await Models\Users::query($db)->select()->first();
        self::assertCount(5, $user?->getAttributes() ?? dict[]);
    }

    public async function testSelectReplacesExistingSelects(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\Users::query($db)->select(#bio)
            ->select(#id, #name)
            ->first();
        self::assertEquals(
            dict['id' => 1, 'name' => 'Ada'],
            $user?->getAttributes(),
        );
    }

    public async function testSelectWithSubQuery(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\Users::query($db)->select(#id, #name)
            ->selectSub(
                Models\Posts::query($db)->select(#title)
                    ->whereRaw(self::postOfUser())
                    ->orderBy(#id)
                    ->limit(1),
                'foo',
            )
            ->first();
        self::assertEquals(
            dict['id' => 1, 'name' => 'Ada', 'foo' => 'Foo Post'],
            $user?->getAttributes(),
        );
    }

    public async function testAddSelect(): Awaitable<void> {
        $db = await self::seed();
        $expected =
            dict['id' => 1, 'name' => 'Ada', 'email' => 'ada@example.org'];
        $user = await Models\Users::query($db)->select(#id)
            ->addSelect(#name, #email)
            ->first();
        self::assertEquals($expected, $user?->getAttributes());
        $user = await Models\Users::query($db)->addSelect(#id, #name, #email)
            ->first();
        self::assertEquals($expected, $user?->getAttributes());
        $user = await Models\Users::query($db)->addSelect()->first();
        self::assertCount(5, $user?->getAttributes() ?? dict[]);
        $user =
            await Models\Users::query($db)->select(#id)->addSelect()->first();
        self::assertEquals(dict['id' => 1], $user?->getAttributes());
    }

    public async function testFromWithAlias(): Awaitable<void> {
        $db = await self::seed();
        self::assertCount(
            3,
            await Models\Users::query($db)->from('alias')->get(),
        );
    }

    public async function testFromWithSubQuery(): Awaitable<void> {
        $db = await self::seed();
        self::assertSame(
            'Fake Post',
            await Models\Users::query($db)
                ->fromSub(
                    Models\Users::query($db)
                        ->selectRaw(
                            Sql::value('Fake Post')->then(Sql::raw(' AS name')),
                        )
                        ->limit(1),
                    'users',
                )
                ->value(#name),
        );
    }

    // Added: joins, with this table's columns qualified after the join.
    public async function testJoins(): Awaitable<void> {
        $db = await self::seed();
        $joined = () ==> Models\Users::query($db)
            ->join(
                Models\Posts::query($db),
                $join ==> $join->on(#id, #user_id),
            );
        self::assertSame(
            vec['Ada', 'Ada', 'Bea'],
            await $joined()->orderBy(#id)->pluck(#name),
        );
        self::assertSame(2, await $joined()->where(#id, 1)->count());

        $users = await $joined()->select(#name)
            ->selectRaw(Sql::column('posts', 'title'))
            ->where(#score, 20)
            ->orderBy(#name)
            ->orderByRaw(Sql::column('posts', 'id'))
            ->get();
        self::assertSame(
            vec[
                dict['name' => 'Ada', 'title' => 'Foo Post'],
                dict['name' => 'Ada', 'title' => 'Bar Post'],
            ],
            Vec\map($users, $user ==> $user->getAttributes()),
        );

        self::assertSame(
            4,
            await Models\Users::query($db)
                ->leftJoin(
                    Models\Posts::query($db),
                    $join ==> $join->on(#id, #user_id),
                )
                ->count(),
        );
        self::assertSame(
            vec['Ada'],
            await Models\Users::query($db)
                ->joinWhere(Models\Posts::query($db), #rating, 4.5)
                ->where(#id, 1)
                ->pluck(#name),
        );
        self::assertSame(
            9,
            await Models\Users::query($db)
                ->crossJoin(Models\Posts::query($db))
                ->count(),
        );
        self::assertSame(
            vec['Bea'],
            await Models\Users::query($db)
                ->joinSub(
                    Models\Posts::query($db)->where(#rating, 3.0),
                    'rated',
                    $join ==> $join->on(#id, #user_id),
                )
                ->pluck(#name),
        );
    }

    // Added: MySQL's lateral join keeps each user's newest post.
    public async function testJoinLateral(): Awaitable<void> {
        $db = await self::seed();
        if ($db->dialect() !== Dialect::MYSQL) return;
        $users = await Models\Users::query($db)->select(#name)
            ->selectRaw(Sql::column('latest', 'title'))
            ->joinLateral(
                Models\Posts::query($db)->select(#title)
                    ->whereRaw(self::postOfUser())
                    ->orderBy(#id, \Hacklar\Direction::DESC)
                    ->limit(1),
                'latest',
            )
            ->orderBy(#id)
            ->get();
        self::assertSame(
            vec[
                dict['name' => 'Ada', 'title' => 'Bar Post'],
                dict['name' => 'Bea', 'title' => 'Baz Post'],
            ],
            Vec\map($users, $user ==> $user->getAttributes()),
        );
    }

    // Added: unions, with orders and limits applying to the whole union.
    public async function testUnions(): Awaitable<void> {
        $db = await self::seed();
        $union = () ==> Models\Users::query($db)->select(#name)
            ->where(#score, 0, Comparison::GT)
            ->union(Models\Posts::query($db)->select(#title));
        self::assertSame(5, await $union()->count());
        self::assertSame(
            vec['Ada', 'Bar Post', 'Baz Post', 'Cy', 'Foo Post'],
            await $union()->orderBy(#name)->pluck(#name),
        );
        self::assertSame(
            vec['Baz Post', 'Cy'],
            await $union()->orderBy(#name)->limit(2)->offset(2)->pluck(#name),
        );
        self::assertSame(
            6,
            await Models\Users::query($db)->select(#name)
                ->unionAll(Models\Posts::query($db)->select(#title))
                ->count(),
        );
        // MySQL cannot reopen the temporary posts table.
        if ($db->dialect() === Dialect::MYSQL) return;
        self::assertSame(
            6,
            await Models\Users::query($db)->select(#name)
                ->unionAll(Models\Posts::query($db)->select(#title))
                ->union(Models\Posts::query($db)->select(#title)->where(#id, 1))
                ->count(),
        );
    }

    // Added: aggregates by function name.
    public async function testAggregates(): Awaitable<void> {
        $db = await self::seed();
        self::assertSame(
            20,
            \Hacklar\Value::integer(
                await Models\Users::query($db)->aggregate(
                    Aggregate::Max,
                    #score,
                ),
            ),
        );
        self::assertSame(
            3,
            await Models\Users::query($db)->numericAggregate(Aggregate::Count),
        );
        self::assertEqualsWithDelta(
            25.0 / 3,
            (float)await Models\Users::query($db)
                ->numericAggregate(Aggregate::Avg, #score),
            0.0001,
        );
        self::assertSame(
            0,
            await Models\Users::query($db)->where(#id, 99)
                ->numericAggregate(Aggregate::Sum, #score),
        );
    }

    // Added: inserts through the query builder.
    public async function testInserts(): Awaitable<void> {
        $db = await self::seed();
        $users = () ==> Models\Users::query($db);
        self::assertTrue(await $users()->insert(vec[
            shape('id' => 4, 'name' => 'Dee', 'email' => 'dee@example.org'),
            shape('id' => 5, 'name' => 'Eve', 'email' => 'eve@example.org'),
        ]));
        self::assertSame(
            1,
            await $users()->insertOrIgnore(vec[
                shape('id' => 5, 'name' => 'Eve', 'email' => 'eve@example.org'),
                shape('id' => 6, 'name' => 'Fay', 'email' => 'fay@example.org'),
            ]),
        );
        self::assertSame(6, await $users()->count());

        self::assertSame(
            2,
            await Models\Posts::query($db)->insertUsing(
                vec[
                    Models\PostsFields::id,
                    Models\PostsFields::user_id,
                    Models\PostsFields::title,
                ],
                $users()->selectRaw(self::postColumns())
                    ->whereIn(#id, vec[4, 5]),
            ),
        );
        self::assertSame(
            vec['Dee', 'Eve'],
            await Models\Posts::query($db)->where(#id, 100, Comparison::GT)
                ->orderBy(#id)
                ->pluck(#title),
        );
        self::assertSame(
            0,
            await Models\Posts::query($db)->insertOrIgnoreUsing(
                vec[
                    Models\PostsFields::id,
                    Models\PostsFields::user_id,
                    Models\PostsFields::title,
                ],
                $users()->selectRaw(self::postColumns())->where(#id, 4),
            ),
        );

        if ($db->dialect() === Dialect::SQLITE) {
            self::assertSame(
                7,
                await $users()->insertGetId(
                    shape(
                        'id' => 7,
                        'name' => 'Gus',
                        'email' => 'gus@example.org',
                    ),
                ),
            );
            self::assertEquals(
                vec[dict['id' => 8]],
                await $users()->insertOrIgnoreReturning(
                    vec[
                        shape(
                            'id' => 1,
                            'name' => 'Ada',
                            'email' => 'ada@example.org',
                        ),
                        shape(
                            'id' => 8,
                            'name' => 'Hal',
                            'email' => 'hal@example.org',
                        ),
                    ],
                    vec[Models\UsersFields::id],
                ),
            );
        }
    }

    // Added: updateOrInsert() updates the first match or inserts.
    public async function testUpdateOrInsert(): Awaitable<void> {
        $db = await self::seed();
        $users = () ==> Models\Users::query($db);
        self::assertTrue(await $users()->updateOrInsert(
            shape('id' => 1, 'name' => 'Ada', 'email' => 'ada@example.org'),
            shape('bio' => 'Mathematician'),
        ));
        self::assertSame(
            'Mathematician',
            await $users()->where(#id, 1)->value(#bio),
        );
        self::assertTrue(await $users()->updateOrInsert(
            shape('id' => 9, 'name' => 'Ivy', 'email' => 'ivy@example.org'),
            shape('score' => 3),
        ));
        self::assertSame(3, await $users()->where(#id, 9)->value(#score));
        self::assertTrue(await $users()->updateOrInsert(
            shape('id' => 9, 'name' => 'Ivy', 'email' => 'ivy@example.org'),
        ));
        self::assertSame(4, await $users()->count());
    }

    // Added: Eloquent writes on a joined query change the joined rows only.
    public async function testJoinedEloquentWrites(): Awaitable<void> {
        $db = await self::seed();
        // MySQL cannot reopen the temporary users table in the subquery.
        if ($db->dialect() === Dialect::MYSQL) return;
        $joined = () ==> Models\Users::query($db)->join(
            Models\Posts::query($db),
            $join ==> $join->on(#id, #user_id)->where(#rating, 3.0),
        );
        self::assertSame(1, await $joined()->update(shape('score' => 50)));
        self::assertSame(
            vec[20, 50, 5],
            await Models\Users::query($db)->orderBy(#id)->pluck(#score),
        );
        self::assertSame(1, await $joined()->delete());
        self::assertSame(
            vec[1, 3],
            await Models\Users::query($db)->orderBy(#id)->pluck(#id),
        );
    }

    // Added: a group limit keeps each user's first post.
    public async function testGroupLimit(): Awaitable<void> {
        $db = await self::seed();
        $posts = await Models\Posts::query($db)->orderBy(#id)
            ->groupLimit(1, #user_id)
            ->get();
        self::assertSame(
            vec[1, 3],
            Vec\sort(Vec\map($posts, $post ==> $post->id)),
        );
        self::assertFalse(
            C\contains_key($posts[0]->getAttributes(), 'laravel_row'),
        );
    }

    // A post id, user id and title for each selected user.
    private static function postColumns(): Sql {
        return Sql::identifier('id')->then(Sql::raw(' + 100, '))
            ->then(Sql::identifier('id'))
            ->then(Sql::raw(', '))
            ->then(Sql::identifier('name'));
    }

    private static function postOfUser(): Sql {
        return Sql::column('posts', 'user_id')->then(Sql::raw(' = '))
            ->then(Sql::column('users', 'id'));
    }

    private static async function seed(): Awaitable<Executor> {
        $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
        $db = await (
            $mysql
                ? \App\connect()
                : \Illuminate\Database\Connectors\SQLiteConnector::open(
                    ':memory:',
                )
        );
        if ($mysql) {
            await $db->execute(
                Sql::raw('DROP TEMPORARY TABLE IF EXISTS users'),
            );
            await $db->execute(
                Sql::raw('DROP TEMPORARY TABLE IF EXISTS posts'),
            );
        }
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE users (id INTEGER PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(255) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        await Models\Users::query($db)->insert(vec[
            shape(
                'id' => 1,
                'name' => 'Ada',
                'email' => 'ada@example.org',
                'score' => 20,
            ),
            shape(
                'id' => 2,
                'name' => 'Bea',
                'email' => 'bea@example.org',
                'score' => 0,
            ),
            shape(
                'id' => 3,
                'name' => 'Cy',
                'email' => 'cy@example.org',
                'score' => 5,
            ),
        ]);
        await Models\Posts::query($db)->insert(vec[
            shape(
                'id' => 1,
                'user_id' => 1,
                'title' => 'Foo Post',
                'rating' => 4.5,
            ),
            shape(
                'id' => 2,
                'user_id' => 1,
                'title' => 'Bar Post',
                'rating' => null,
            ),
            shape(
                'id' => 3,
                'user_id' => 2,
                'title' => 'Baz Post',
                'rating' => 3.0,
            ),
        ]);
        return $db;
    }
}

<<__EntryPoint>>
async function integration_query_builder_test(): Awaitable<void> {
    await (new QueryBuilderTest())->run();
}
