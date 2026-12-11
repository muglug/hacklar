namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToTest.php.
 *
 * The relation is the fixture DbtEbPost::user(), a belongsTo of DbtEbUser
 * on the nullable user_id, over in-memory SQLite instead of a mocked
 * builder and related model. Hack-forced differences:
 *
 * - withDefault() takes a callback; Laravel's array default is the
 *   callback that sets those attributes.
 * - The typed builder binds the eager IN list and quotes with backticks,
 *   so the SQL assertions check the WHERE tail and the bindings.
 *
 * Left out:
 * - testIdsInEagerConstraintsCanBeBackedEnum and the Stringable and enum
 *   results of testModelsAreProperlyMatchedToParents: foreign keys are
 *   typed integers.
 * - testAssociateMethodSetsForeignKeyOnModelById: associate() takes the
 *   typed related model.
 * - testDefaultEagerConstraintsWhenIncrementingAndNonIntKeyType: the
 *   fixture keys are integers; string keys bind the same way.
 */
final class DatabaseEloquentBelongsToTest extends TestCase {
    private static function post(
        Connection $db,
        ?int $userId,
    ): Models\DbtEbPost {
        $post = new Models\DbtEbPost($db);
        $post->user_id = $userId;
        return $post;
    }

    private static function user(Connection $db, int $id): Models\DbtEbUser {
        $user = new Models\DbtEbUser($db);
        $user->id = $id;
        $user->name = 'user'.$id;
        return $user;
    }

    public async function testBelongsToWithDefault(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $result = await self::post($db, 99)->user()
            ->withDefault()
            ->getResults();
        self::assertTrue($result is Models\DbtEbUser);
        self::assertFalse($result?->exists ?? true);
    }

    public async function testBelongsToWithDynamicDefault(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $result = await self::post($db, 99)
            ->user()
            ->withDefault(($user, $_) ==> {
                $user->name = 'taylor';
            })
            ->getResults();
        self::assertSame('taylor', $result?->name);
    }

    public async function testBelongsToWithArrayDefault(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $result = await self::post($db, 99)
            ->user()
            ->withDefault(
                ($user, $_) ==> $user->fill(shape('name' => 'taylor')),
            )
            ->getResults();
        self::assertSame('taylor', $result?->name);
    }

    public async function testEagerConstraintsAreProperlyAdded(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 1)->user();
        $relation->addEagerConstraints(vec[
            self::post($db, 1),
            self::post($db, 2),
            self::post($db, 1),
        ]);
        self::assertStringEndsWith(
            'WHERE `dbt_eb_users`.`id` = ? AND `dbt_eb_users`.`id` IN (?, ?)',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(vec[1, 1, 2], $relation->getQuery()->getBindings());
    }

    public async function testIdsInEagerConstraintsCanBeZero(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 1)->user();
        $relation->addEagerConstraints(
            vec[self::post($db, 1), self::post($db, 0)],
        );
        self::assertSame(vec[1, 0, 1], $relation->getQuery()->getBindings());
    }

    public async function testRelationIsProperlyInitialized(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 1)->user();
        $model = self::post($db, 2);
        $models = $relation->initRelation(vec[$model], 'user');
        self::assertTrue($models[0] === $model);
        self::assertTrue($model->relationLoaded(#user));
        self::assertNull($model->getRelation(#user));
    }

    public async function testModelsAreProperlyMatchedToParents(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 1)->user();
        $models = $relation->match(
            vec[self::post($db, 1), self::post($db, 2), self::post($db, 3)],
            vec[self::user($db, 1), self::user($db, 2), self::user($db, 3)],
            'user',
        );
        self::assertSame(1, $models[0]->getRelation(#user)?->id);
        self::assertSame(2, $models[1]->getRelation(#user)?->id);
        self::assertSame(3, $models[2]->getRelation(#user)?->id);
    }

    public async function testAssociateMethodSetsForeignKeyOnModel(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, null)->user();
        $associate = self::user($db, 1);
        $child = $relation->associate($associate);
        self::assertSame(1, $child->getAttribute(#user_id));
        self::assertTrue($child->getRelation(#user) === $associate);
    }

    public async function testDissociateMethodUnsetsForeignKeyOnModel(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 5)->user();
        $child = $relation->dissociate();
        self::assertNull($child->getAttribute(#user_id));
        self::assertTrue($child->relationLoaded(#user));
        self::assertNull($child->getRelation(#user));
    }

    public async function testDefaultEagerConstraintsWhenIncrementing(
    ): Awaitable<void> {
        $db = await eloquent_builder_database();
        $relation = self::post($db, 1)->user();
        $relation->addEagerConstraints(vec[
            self::post($db, null),
            self::post($db, null),
        ]);
        self::assertSame(vec[], await $relation->getEager());
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_test(): Awaitable<void> {
    await (new DatabaseEloquentBelongsToTest())->run();
}
