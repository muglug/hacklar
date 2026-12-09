namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneTest.php.
 *
 * The relation is the fixture RelUser::contract(), a hasOne of RelContract
 * on user_id, over an in-memory SQLite database instead of a stub model
 * with a hand-built builder.
 *
 * Hack-forced differences:
 * - The typed builder selects the table's columns by name and quotes
 *   identifiers with backticks, so the SQL assertions check the WHERE
 *   tail. The eager IN list binds its keys, where Laravel inlines
 *   integer keys.
 * - match() takes the related models with their typed integer foreign
 *   keys, so the Stringable foreign key of testModelsAreProperlyMatchedToParents
 *   is left out.
 * - testRelationCountQueryCanBeBuilt is left out: existence queries are
 *   built from the relation label (see the whereHas ports), not from a
 *   relation and two builders.
 */
final class DatabaseEloquentHasOneTest extends TestCase {
    public async function testRelationIsProperlyInitialized(): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->contract();
        $model = self::user($db, 2);

        $models = $relation->initRelation(vec[$model], 'contract');

        self::assertSame(vec[$model], $models);
        self::assertTrue(
            $model->relationLoaded(Models\RelUserRelations::contract),
        );
        self::assertNull(
            $model->getRelation(Models\RelUserRelations::contract),
        );
    }

    public async function testEagerConstraintsAreProperlyAdded(
    ): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->contract();

        $relation->addEagerConstraints(
            vec[self::user($db, 1), self::user($db, 2)],
        );

        self::assertStringEndsWith(
            ' FROM `rel_contracts` WHERE `rel_contracts`.`user_id` = ? AND `rel_contracts`.`user_id` IS NOT NULL AND `rel_contracts`.`user_id` IN (?, ?)',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(vec[1, 1, 2], $relation->getQuery()->getBindings());
    }

    public async function testModelsAreProperlyMatchedToParents(
    ): Awaitable<void> {
        $db = await relation_database();
        $relation = self::user($db, 1)->contract();
        $result1 = self::contract($db, 1, 1);
        $result2 = self::contract($db, 2, 2);
        $model1 = self::user($db, 1);
        $model2 = self::user($db, 2);
        $model3 = self::user($db, 3);

        $models = $relation->match(
            vec[$model1, $model2, $model3],
            vec[$result1, $result2],
            'contract',
        );

        self::assertSame(
            1,
            $models[0]->getRelation(Models\RelUserRelations::contract)
                ?->user_id,
        );
        self::assertSame(
            2,
            $models[1]->getRelation(Models\RelUserRelations::contract)
                ?->user_id,
        );
        self::assertFalse(
            $models[2]->relationLoaded(Models\RelUserRelations::contract),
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

    private static function contract(
        \Illuminate\Database\Connection $db,
        int $id,
        int $userId,
    ): Models\RelContract {
        return new Models\RelContract(
            $db,
            shape('id' => $id, 'user_id' => $userId, 'title' => 'Contract'),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_one_test(): Awaitable<void> {
    await (new DatabaseEloquentHasOneTest())->run();
}
