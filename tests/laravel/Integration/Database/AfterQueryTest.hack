namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/AfterQueryTest.php.
 *
 * The models are the generated DbtAq* fixtures over in-memory SQLite:
 * users belong to many posts through dbt_aq_users_posts and reach their
 * team mates through the teams they own.
 *
 * Hack-forced differences:
 * - After-query callbacks receive and may return the typed vec of models,
 *   so the "alter returned result" cases replace the result with another
 *   vec of models instead of a collection of strings.
 *
 * Left out:
 * - The base-builder cases (toBase()->afterQuery(), the base cursor and
 *   pluck variants) and testAfterQueryOnEloquentPluck: afterQuery() is an
 *   Eloquent builder hook over hydrated models; the typed query builder's
 *   rows and pluck() values have no callback chain.
 * - testAfterQueryKeyByOnEagerBelongsToManyRelationship: eager-loaded
 *   relations are vecs, not keyed collections.
 */
final class AfterQueryTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_aq_users (id INTEGER PRIMARY KEY AUTOINCREMENT, team_id INTEGER NOT NULL DEFAULT 0)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_aq_teams (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_aq_posts (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_aq_users_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, post_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        return $db;
    }

    private static function ids<T as Models\DbtAqUser>(
        vec<T> $users,
    ): vec<int> {
        return Vec\map($users, $user ==> $user->id);
    }

    public async function testAfterQueryOnEloquentBuilder(): Awaitable<void> {
        $db = await self::database();
        await Models\DbtAqUser::create($db, shape());
        await Models\DbtAqUser::create($db, shape());

        $afterQueryIds = new Ref(vec[]);
        $users = await Models\DbtAqUser::query($db)
            ->afterQuery($users ==> {
                $afterQueryIds->value =
                    Vec\concat($afterQueryIds->value, self::ids($users));
                self::assertContainsOnlyInstancesOf(
                    Models\DbtAqUser::class,
                    $users,
                );
                return null;
            })
            ->get();

        self::assertCount(2, $users);
        self::assertEqualsCanonicalizing(
            $afterQueryIds->value,
            self::ids($users),
        );
    }

    public async function testAfterQueryOnEloquentCursor(): Awaitable<void> {
        $db = await self::database();
        await Models\DbtAqUser::create($db, shape());
        await Models\DbtAqUser::create($db, shape());

        $afterQueryIds = new Ref(vec[]);
        $cursor = Models\DbtAqUser::query($db)
            ->afterQuery($users ==> {
                $afterQueryIds->value =
                    Vec\concat($afterQueryIds->value, self::ids($users));
                return null;
            })
            ->cursor();
        $users = vec[];
        foreach ($cursor await as $user)
            $users[] = $user;

        self::assertCount(2, $users);
        self::assertEqualsCanonicalizing(
            $afterQueryIds->value,
            self::ids($users),
        );
    }

    public async function testAfterQueryHookOnBelongsToManyRelationship(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtAqUser::create($db, shape());
        $firstPost = await Models\DbtAqPost::create($db, shape());
        $secondPost = await Models\DbtAqPost::create($db, shape());
        await $user->posts()->attach($db, keyset[$firstPost->id]);
        await $user->posts()->attach($db, keyset[$secondPost->id]);

        $afterQueryIds = new Ref(vec[]);
        $posts = await $user->posts()
            ->afterQuery($posts ==> {
                $afterQueryIds->value = Vec\concat(
                    $afterQueryIds->value,
                    Vec\map($posts, $post ==> $post->id),
                );
                self::assertContainsOnlyInstancesOf(
                    Models\DbtAqPost::class,
                    $posts,
                );
                return null;
            })
            ->get();

        self::assertCount(2, $posts);
        self::assertEqualsCanonicalizing(
            $afterQueryIds->value,
            Vec\map($posts, $post ==> $post->id),
        );
    }

    public async function testAfterQueryHookOnHasManyThroughRelationship(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtAqUser::create($db, shape());
        $team =
            await Models\DbtAqTeam::create($db, shape('owner_id' => $user->id));
        await Models\DbtAqUser::create($db, shape('team_id' => $team->id));
        await Models\DbtAqUser::create($db, shape('team_id' => $team->id));

        $afterQueryIds = new Ref(vec[]);
        $teamMates = await $user->teamMates()
            ->afterQuery($teamMates ==> {
                $afterQueryIds->value =
                    Vec\concat($afterQueryIds->value, self::ids($teamMates));
                self::assertContainsOnlyInstancesOf(
                    Models\DbtAqUser::class,
                    $teamMates,
                );
                return null;
            })
            ->get();

        self::assertCount(2, $teamMates);
        self::assertEqualsCanonicalizing(
            $afterQueryIds->value,
            self::ids($teamMates),
        );
    }

    public async function testAfterQueryOnEloquentBuilderCanAlterReturnedResult(
    ): Awaitable<void> {
        $db = await self::database();
        $firstUser = await Models\DbtAqUser::create($db, shape());
        $secondUser = await Models\DbtAqUser::create($db, shape());

        $users = await Models\DbtAqUser::query($db)
            ->afterQuery($users ==> vec[C\firstx($users)])
            ->get();
        self::assertSame(vec[$firstUser->id], self::ids($users));

        $cursor = Models\DbtAqUser::query($db)
            ->afterQuery(
                $users ==> Vec\filter($users, $u ==> $u->id !== $firstUser->id),
            )
            ->cursor();
        $remaining = vec[];
        foreach ($cursor await as $user)
            $remaining[] = $user->id;
        self::assertSame(vec[$secondUser->id], $remaining);

        $firstPost = await Models\DbtAqPost::create($db, shape());
        $secondPost = await Models\DbtAqPost::create($db, shape());
        await $firstUser->posts()
            ->attach($db, keyset[$firstPost->id, $secondPost->id]);
        $posts = await $firstUser->posts()
            ->afterQuery($posts ==> vec[C\lastx($posts)])
            ->get();
        self::assertSame(vec[$secondPost->id], Vec\map($posts, $p ==> $p->id));

        $team = await Models\DbtAqTeam::create(
            $db,
            shape('owner_id' => $firstUser->id),
        );
        await Models\DbtAqUser::create($db, shape('team_id' => $team->id));
        $teamMates = await $firstUser->teamMates()
            ->afterQuery($_teamMates ==> vec[])
            ->get();
        self::assertSame(vec[], $teamMates);

        $async = await Models\DbtAqUser::query($db)
            ->afterQuery(async $_users ==> vec[])
            ->get();
        self::assertSame(vec[], $async);
    }
}

<<__EntryPoint>>
async function laravel_integration_database_after_query_test(
): Awaitable<void> {
    await (new AfterQueryTest())->run();
}
