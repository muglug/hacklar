namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentInverseRelationHasOneTest.php.
 *
 * The parent and child are the RelUser and RelContract fixtures, with
 * contract() as the has-one relation and RelContract's user() as its
 * inverse. inverse() takes the child's typed relation label instead of a
 * relation name. Factories become explicit creates.
 *
 * Left out:
 * - testHasOneInverseRelationIsProperlySetToParentWhenEagerLoaded: eager
 *   constraints receive the related query, not the relation, so inverse()
 *   is set on relation objects only.
 */
final class DatabaseEloquentInverseRelationHasOneTest extends TestCase {
    private static async function user(
        Connection $db,
        int $id,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create(
            shape(
                'id' => $id,
                'email' => 'user'.$id.'@laravel.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
    }

    private static function assertInverse(
        Models\RelUser $parent,
        Models\RelContract $child,
    ): void {
        self::assertTrue(
            $child->relationLoaded(Models\RelContractRelations::user),
        );
        self::assertSame(
            $parent,
            $child->getRelation(Models\RelContractRelations::user),
        );
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenLazyLoaded(
    ): Awaitable<void> {
        $db = await relation_database();
        for ($i = 1; $i <= 5; $i++) {
            $user = await self::user($db, $i);
            await Models\RelContract::create(
                shape('id' => $i, 'user_id' => $user->id, 'title' => 'C'.$i),
                $db,
            );
        }

        foreach (await Models\RelUser::query($db)->get() as $parent) {
            self::assertFalse(
                $parent->relationLoaded(Models\RelUserRelations::contract),
            );
            $child = await $parent->contract()
                ->inverse(Models\RelContractRelations::user)
                ->getResults();
            invariant($child is nonnull, 'Each user has a contract');
            self::assertInverse($parent, $child);
        }
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenMaking(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);

        $child = $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->make(shape('id' => 1, 'title' => 'C'));

        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenCreating(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);

        $child = await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->create(shape('id' => 1, 'title' => 'C'));

        self::assertTrue($child->exists);
        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenCreatingQuietly(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);

        $child = await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->createQuietly(shape('id' => 1, 'title' => 'C'));

        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenForceCreating(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);

        $child = await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->forceCreate(shape('id' => 1, 'title' => 'C'));

        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenSaving(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);
        $child = new Models\RelContract(
            $db,
            shape('id' => 1, 'user_id' => 0, 'title' => 'C'),
        );

        self::assertFalse(
            $child->relationLoaded(Models\RelContractRelations::user),
        );
        await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->save($child);

        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenSavingQuietly(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);
        $child = new Models\RelContract(
            $db,
            shape('id' => 1, 'user_id' => 0, 'title' => 'C'),
        );

        self::assertFalse(
            $child->relationLoaded(Models\RelContractRelations::user),
        );
        await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->saveQuietly($child);

        self::assertInverse($parent, $child);
    }

    public async function testHasOneInverseRelationIsProperlySetToParentWhenUpdating(
    ): Awaitable<void> {
        $db = await relation_database();
        $parent = await self::user($db, 1);
        $other = await self::user($db, 2);
        $child = await Models\RelContract::create(
            shape('id' => 1, 'user_id' => $other->id, 'title' => 'C'),
            $db,
        );

        self::assertTrue($parent->isNot(await $child->user()->getResults()));

        await $parent->contract()
            ->inverse(Models\RelContractRelations::user)
            ->save($child);

        self::assertTrue(
            $parent->is($child->getRelation(Models\RelContractRelations::user)),
        );
        self::assertInverse($parent, $child);
    }
}

<<__EntryPoint>>
async function laravel_database_inverse_relation_has_one_test(
): Awaitable<void> {
    await (new DatabaseEloquentInverseRelationHasOneTest())->run();
}
