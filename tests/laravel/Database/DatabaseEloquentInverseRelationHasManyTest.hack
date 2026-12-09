namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentInverseRelationHasManyTest.php.
 *
 * inverse() takes the related model's typed relation label instead of an
 * optional relation name, so there is no guessing and no exception for a
 * missing relation. The fixture models are RelUser and RelPost over an
 * in-memory SQLite database.
 *
 * Left out:
 * - The eager-loading cases (with() and load()): eager constraints receive
 *   the related query, not the relation, so inverse() is set on relation
 *   objects only.
 * - The guessing cases (testItGuessesRelationName*, the morph-map cases,
 *   testExceptionIsThrownWhenNoRelationship*): the label names the relation.
 * - testHasManyInverseRelationIsProperlySetToParentWhenUpdatingMany: needs
 *   model factories.
 */
final class DatabaseEloquentInverseRelationHasManyTest extends TestCase {
    public async function testHasManyInverseRelationIsProperlySetToParentWhenLazyLoaded(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        await self::posts($db, $user);

        $posts = await $user->posts()
            ->inverse(Models\RelPostRelations::user)
            ->getResults();

        self::assertCount(3, $posts);
        foreach ($posts as $post) {
            self::assertTrue(
                $post->relationLoaded(Models\RelPostRelations::user),
            );
            self::assertSame(
                $user,
                $post->getRelation(Models\RelPostRelations::user),
            );
        }
    }

    public async function testHasManyInverseRelationIsNotSetWithoutInverse(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        await self::posts($db, $user);

        $relation = $user->posts()
            ->inverse(Models\RelPostRelations::user)
            ->withoutInverse();
        $posts = await $relation->getResults();

        self::assertNull($relation->getInverseRelationship());
        foreach ($posts as $post) {
            self::assertFalse(
                $post->relationLoaded(Models\RelPostRelations::user),
            );
        }
    }

    public async function testHasManyInverseRelationIsProperlySetToParentWhenMakingMany(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);

        $posts = $user->posts()
            ->inverse(Models\RelPostRelations::user)
            ->makeMany(vec[
                shape('id' => 1, 'title' => 'one'),
                shape('id' => 2, 'title' => 'two'),
            ]);

        foreach ($posts as $post) {
            self::assertSame(
                $user,
                $post->getRelation(Models\RelPostRelations::user),
            );
        }
    }

    public async function testHasManyInverseRelationIsProperlySetToParentWhenCreatingMany(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);

        $posts = await $user->posts()
            ->inverse(Models\RelPostRelations::user)
            ->createMany(vec[
                shape('id' => 1, 'title' => 'one'),
                shape('id' => 2, 'title' => 'two'),
            ]);

        foreach ($posts as $post) {
            self::assertTrue($post->exists);
            self::assertSame(
                $user,
                $post->getRelation(Models\RelPostRelations::user),
            );
        }
    }

    public async function testHasManyInverseRelationIsProperlySetToParentWhenCreatingManyQuietly(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);

        $posts = await $user->posts()
            ->chaperone(Models\RelPostRelations::user)
            ->createManyQuietly(vec[shape('id' => 1, 'title' => 'one')]);

        self::assertSame(
            $user,
            $posts[0]->getRelation(Models\RelPostRelations::user),
        );
    }

    public async function testHasManyInverseRelationIsProperlySetToParentWhenSavingMany(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);
        $posts = vec[
            new Models\RelPost(
                $db,
                shape('id' => 1, 'user_id' => 0, 'title' => 'one'),
            ),
            new Models\RelPost(
                $db,
                shape('id' => 2, 'user_id' => 0, 'title' => 'two'),
            ),
        ];

        await $user->posts()
            ->inverse(Models\RelPostRelations::user)
            ->saveMany($posts);

        foreach ($posts as $post) {
            self::assertSame(1, $post->user_id);
            self::assertSame(
                $user,
                $post->getRelation(Models\RelPostRelations::user),
            );
        }
    }

    public async function testInverseRelationshipName(): Awaitable<void> {
        $db = await relation_database();
        $user = await self::user($db);

        self::assertSame(
            'user',
            $user->posts()
                ->inverse(Models\RelPostRelations::user)
                ->getInverseRelationship(),
        );
        self::assertNull($user->posts()->getInverseRelationship());
    }

    private static async function user(
        Connection $db,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'taylor@laravel.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
    }

    private static async function posts(
        Connection $db,
        Models\RelUser $user,
    ): Awaitable<void> {
        for ($i = 1; $i <= 3; $i++) {
            await $user->posts()
                ->create(shape('id' => $i, 'title' => 'Post '.$i));
        }
        await Models\RelPost::create(
            shape('id' => 4, 'user_id' => 2, 'title' => 'Other'),
            $db,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_inverse_relation_has_many_test(
): Awaitable<void> {
    await (new DatabaseEloquentInverseRelationHasManyTest())->run();
}
