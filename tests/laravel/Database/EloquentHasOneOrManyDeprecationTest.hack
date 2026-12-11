namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/EloquentHasOneOrManyDeprecationTest.php.
 *
 * Upstream checks that match() skips a parent whose local key is null
 * without a deprecation notice. The relations are the fixtures'
 * DbtEbUser::posts() (has many) and RelUser::contract() (has one); a parent
 * without a key is a new model whose id was never set. Foreign keys are
 * typed integers, so the empty-string foreign key of the has-many case is a
 * post of another user.
 */
final class EloquentHasOneOrManyDeprecationTest extends TestCase {
    public async function testHasManyMatchWithNullLocalKey(): Awaitable<void> {
        $db = await eloquent_builder_database();
        $parent = new Models\DbtEbUser($db);
        $parent->id = 1;
        $model1 = new Models\DbtEbUser($db);
        $model1->id = 1;
        $model2 = new Models\DbtEbUser($db);
        $result1 = new Models\DbtEbPost(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'one'),
        );
        $result2 = new Models\DbtEbPost(
            $db,
            shape('id' => 2, 'user_id' => 7, 'title' => 'two'),
        );

        $models = $parent->posts()
            ->match(vec[$model1, $model2], vec[$result1, $result2], 'posts');

        self::assertCount(1, $models[0]->getRelation(#posts));
        self::assertFalse($models[1]->relationLoaded(#posts));
    }

    public async function testHasOneMatchWithNullLocalKey(): Awaitable<void> {
        $db = await relation_database();
        $parent = new Models\RelUser($db);
        $parent->id = 1;
        $model1 = new Models\RelUser($db);
        $model1->id = 1;
        $model2 = new Models\RelUser($db);
        $result1 = new Models\RelContract(
            $db,
            shape('id' => 1, 'user_id' => 1, 'title' => 'Contract'),
        );

        $models = $parent->contract()
            ->match(vec[$model1, $model2], vec[$result1], 'contract');

        self::assertTrue(
            $models[0]->getRelation(#contract) is Models\RelContract,
        );
        self::assertFalse($models[1]->relationLoaded(#contract));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_one_or_many_deprecation_test(
): Awaitable<void> {
    await (new EloquentHasOneOrManyDeprecationTest())->run();
}
