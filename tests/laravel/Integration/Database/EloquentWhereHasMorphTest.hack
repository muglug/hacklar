namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Database\MorphTypeQuery;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentWhereHasMorphTest.php.
 *
 * Notes morph to Posts ('post') and Users ('member') through the generated
 * Notes::subjectRelation(), in place of comments on posts and videos.
 * Hack-forced differences:
 *
 * - Laravel takes the morph types by class name and one closure for every
 *   type's query. Each type here is a MorphTypeQuery with its own typed,
 *   already narrowed query; morphTypeQueries() lists every declared type in
 *   place of "*".
 * - whereMorphRelation names the column by string, compared in each type's
 *   table, since a column label belongs to one model.
 *
 * Left out: the morph map and owner key cases (the generated relation
 * stores aliases and owner keys), the soft-delete cases (the fixture
 * targets do not soft delete), the "*" cases that also match rows with a
 * null morph type (the types are listed, so there is no wildcard to
 * detect), and testModelScopesAreAccessible (scopes are typed per query).
 */
final class EloquentWhereHasMorphTest extends TestCase {
    public async function testWhereHasMorph(): Awaitable<void> {
        $db = await self::database();
        $notes = await Models\Notes::query($db)
            ->whereHasMorph($this->relation($db), self::titled($db, 'foo'))
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 3], $notes);
    }

    public async function testWhereHasMorphWithWildcard(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $notes = await Models\Notes::query($db)
            ->whereHasMorph($relation, $relation->morphTypeQueries())
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 2, 3, 4], $notes);
    }

    public async function testHasMorph(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $notes = await Models\Notes::query($db)
            ->hasMorph($relation, $relation->morphTypeQueries(vec['post']))
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 2], $notes);
    }

    public async function testOrHasMorph(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $notes = await Models\Notes::query($db)
            ->where(#id, 1)
            ->orHasMorph($relation, $relation->morphTypeQueries(vec['member']))
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 3, 4], $notes);
    }

    public async function testDoesntHaveMorph(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $notes = await Models\Notes::query($db)
            ->doesntHaveMorph(
                $relation,
                $relation->morphTypeQueries(vec['post']),
            )
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[6], $notes);
    }

    public async function testOrDoesntHaveMorph(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $notes = await Models\Notes::query($db)
            ->where(#id, 1)
            ->orDoesntHaveMorph(
                $relation,
                $relation->morphTypeQueries(vec['post']),
            )
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 6], $notes);
    }

    public async function testOrWhereHasMorph(): Awaitable<void> {
        $db = await self::database();
        $notes = await Models\Notes::query($db)
            ->where(#id, 2)
            ->orWhereHasMorph(
                $this->relation($db),
                vec[
                    MorphTypeQuery::of(
                        'member',
                        Models\Users::query($db)->where(#name, 'foo'),
                    ),
                ],
            )
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[2, 3], $notes);
    }

    public async function testWhereDoesntHaveMorph(): Awaitable<void> {
        $db = await self::database();
        $notes = await Models\Notes::query($db)
            ->whereDoesntHaveMorph(
                $this->relation($db),
                vec[
                    MorphTypeQuery::of(
                        'post',
                        Models\Posts::query($db)->where(#title, 'foo'),
                    ),
                ],
            )
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[2, 6], $notes);
    }

    public async function testOrWhereDoesntHaveMorph(): Awaitable<void> {
        $db = await self::database();
        $notes = await Models\Notes::query($db)
            ->where(#id, 1)
            ->orWhereDoesntHaveMorph(
                $this->relation($db),
                vec[
                    MorphTypeQuery::of(
                        'post',
                        Models\Posts::query($db)->where(#title, 'foo'),
                    ),
                ],
            )
            ->orderBy(#id)
            ->pluck(#id);
        self::assertSame(vec[1, 2, 6], $notes);
    }

    public async function testWhereDoesntHaveMorphWithNoTypes(
    ): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        self::assertSame(
            6,
            await Models\Notes::query($db)
                ->whereDoesntHaveMorph($relation, vec[])
                ->count(),
        );
        self::assertSame(
            0,
            await Models\Notes::query($db)
                ->whereHasMorph($relation, vec[])
                ->count(),
        );
    }

    public async function testWhereMorphRelation(): Awaitable<void> {
        $db = await self::database();
        $relation = $this->relation($db);
        $types = $relation->morphTypeQueries();
        self::assertSame(
            vec[2],
            await Models\Notes::query($db)
                ->whereMorphRelation($relation, $types, 'id', 2)
                ->whereMorphRelation(
                    $relation,
                    $relation->morphTypeQueries(vec['post']),
                    'id',
                    2,
                )
                ->pluck(#id),
        );
        self::assertSame(
            vec[2, 3, 4],
            await Models\Notes::query($db)
                ->where(#id, 99)
                ->orWhereMorphRelation(
                    $relation,
                    $types,
                    'id',
                    1,
                    \Hacklar\Comparison::NE,
                )
                ->orWhereMorphRelation(
                    $relation,
                    $relation->morphTypeQueries(vec['member']),
                    'name',
                    'Ada',
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
        self::assertSame(
            vec[2, 6],
            await Models\Notes::query($db)
                ->whereMorphDoesntHaveRelation(
                    $relation,
                    $relation->morphTypeQueries(vec['post']),
                    'title',
                    'foo',
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
        self::assertSame(
            vec[1, 2, 6],
            await Models\Notes::query($db)
                ->where(#id, 1)
                ->orWhereMorphDoesntHaveRelation(
                    $relation,
                    $relation->morphTypeQueries(vec['post']),
                    'title',
                    'foo',
                )
                ->orderBy(#id)
                ->pluck(#id),
        );
    }

    private function relation(
        Connection $db,
    ): \HackCompat\Database\MorphToRelation<nothing> {
        return (new Models\Notes($db, shape('id' => 0, 'body' => '')))
            ->subjectRelation();
    }

    // Posts and users whose title or name matches.
    private static function titled(
        Connection $db,
        string $value,
    ): vec<MorphTypeQuery> {
        return vec[
            MorphTypeQuery::of(
                'post',
                Models\Posts::query($db)->where(#title, $value),
            ),
            MorphTypeQuery::of(
                'member',
                Models\Users::query($db)->where(#name, $value),
            ),
        ];
    }

    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
        ));
        await Models\Users::create(
            shape('id' => 1, 'name' => 'Ada', 'email' => 'ada@example.test'),
            $db,
        );
        await Models\Users::create(
            shape('id' => 2, 'name' => 'foo', 'email' => 'foo@example.test'),
            $db,
        );
        await Models\Posts::create(
            shape('id' => 1, 'user_id' => 1, 'title' => 'foo'),
            $db,
        );
        await Models\Posts::create(
            shape('id' => 2, 'user_id' => 1, 'title' => 'bar'),
            $db,
        );
        foreach (
            vec[
                tuple(1, 'post', 1),
                tuple(2, 'post', 2),
                tuple(3, 'member', 2),
                tuple(4, 'member', 1),
                tuple(5, null, null),
                tuple(6, 'post', 99),
            ] as list($id, $type, $key)
        ) {
            await Models\Notes::create(
                shape(
                    'id' => $id,
                    'body' => 'Note',
                    'subject_type' => $type,
                    'subject_id' => $key,
                ),
                $db,
            );
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_where_has_morph_test(
): Awaitable<void> {
    await (new EloquentWhereHasMorphTest())->run();
}
