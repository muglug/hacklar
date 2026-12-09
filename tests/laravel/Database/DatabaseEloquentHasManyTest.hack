namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasManyTest.php.
 *
 * The relation is the fixture RelUser::posts(), a hasMany of RelPost on
 * user_id, over an in-memory SQLite database instead of a stub model with
 * a hand-built builder.
 *
 * Hack-forced differences:
 * - The typed builder selects the table's columns by name and quotes
 *   identifiers with backticks, so the SQL assertions check the WHERE
 *   tail. The eager IN list binds its keys, where Laravel inlines
 *   integer keys.
 * - A model with no matches keeps the empty collection initRelation()
 *   gave it; match() leaves its relation unset, as Laravel's does.
 *
 * Left out:
 * - testEagerConstraintsAreProperlyAddedWithStringKey: generated keys
 *   have a fixed type, so setKeyType('string') has no counterpart.
 */
final class DatabaseEloquentHasManyTest extends TestCase {
    public async function testRelationIsProperlyInitialized(): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->posts();
        $model = self::user($db, 2);

        $models = $relation->initRelation(vec[$model], 'posts');

        self::assertSame(vec[$model], $models);
        self::assertSame(
            vec[],
            $model->getRelation(Models\RelUserRelations::posts),
        );
    }

    public async function testEagerConstraintsAreProperlyAdded(
    ): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->posts();

        $relation->addEagerConstraints(
            vec[self::user($db, 1), self::user($db, 2)],
        );

        self::assertStringEndsWith(
            ' FROM `rel_posts` WHERE `rel_posts`.`user_id` = ? AND `rel_posts`.`user_id` IS NOT NULL AND `rel_posts`.`user_id` IN (?, ?)',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(vec[1, 1, 2], $relation->getQuery()->getBindings());
    }

    public async function testModelsAreProperlyMatchedToParents(
    ): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->posts();
        $result1 = self::post($db, 1, 1);
        $result2 = self::post($db, 2, 2);
        $result3 = self::post($db, 3, 2);

        $models = $relation->match(
            vec[self::user($db, 1), self::user($db, 2), self::user($db, 3)],
            vec[$result1, $result2, $result3],
            'posts',
        );

        $first = $models[0]->getRelation(Models\RelUserRelations::posts);
        self::assertCount(1, $first);
        self::assertSame(1, $first[0]->user_id);
        $second = $models[1]->getRelation(Models\RelUserRelations::posts);
        self::assertCount(2, $second);
        self::assertSame(2, $second[0]->user_id);
        self::assertSame(2, $second[1]->user_id);
        self::assertFalse(
            $models[2]->relationLoaded(Models\RelUserRelations::posts),
        );
    }

    private static function user(
        \Illuminate\Database\Connection $db,
        int $id,
    ): Models\RelUser {
        $user = new Models\RelUser($db);
        $user->id = $id;
        return $user;
    }

    private static function post(
        \Illuminate\Database\Connection $db,
        int $id,
        int $userId,
    ): Models\RelPost {
        return new Models\RelPost(
            $db,
            shape('id' => $id, 'user_id' => $userId, 'title' => 'Post'),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_many_test(): Awaitable<void> {
    await (new DatabaseEloquentHasManyTest())->run();
}
