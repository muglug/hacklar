namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\SoftDeletingScope;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphToGlobalScopesTest.php.
 *
 * The soft-deleting posts and the comments are the fixtures DbtMoUser and
 * DbtMoAction (whose target morphs to it as 'user') over an in-memory
 * SQLite database. The eager-load closures are the morphTo label's
 * per-alias constraint, and the lazy load constrains the generated lookup
 * through targetRelation()->constrain().
 *
 * Left out:
 * - testRelationIsReleasedWithoutGarbageCollectionAfterSoftDeleteConstraint:
 *   it checks PHP's reference counting with WeakReference and
 *   gc_disable(), which HHVM does not offer.
 */
final class EloquentMorphToGlobalScopesTest extends TestCase {
    public async function testWithGlobalScopes(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoAction::query($db)
            ->with(Models\DbtMoActionRelations::target)
            ->orderBy(#id)
            ->get();

        self::assertNotNull(
            $comments[0]->getRelation(Models\DbtMoActionRelations::target),
        );
        self::assertNull(
            $comments[1]->getRelation(Models\DbtMoActionRelations::target),
        );
    }

    public async function testWithoutGlobalScope(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoAction::query($db)
            ->with(
                Models\DbtMoActionRelations::target->constrain(shape(
                    'user' => (Models\DbtMoUserQuery $query) ==>
                        $query->withoutGlobalScopes(vec[
                            nameof SoftDeletingScope,
                        ]),
                )),
            )
            ->orderBy(#id)
            ->get();

        self::assertNotNull(
            $comments[0]->getRelation(Models\DbtMoActionRelations::target),
        );
        self::assertNotNull(
            $comments[1]->getRelation(Models\DbtMoActionRelations::target),
        );
    }

    public async function testWithoutGlobalScopes(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoAction::query($db)
            ->with(
                Models\DbtMoActionRelations::target->constrain(shape(
                    'user' => (Models\DbtMoUserQuery $query) ==>
                        $query->withoutGlobalScopes(),
                )),
            )
            ->orderBy(#id)
            ->get();

        self::assertNotNull(
            $comments[0]->getRelation(Models\DbtMoActionRelations::target),
        );
        self::assertNotNull(
            $comments[1]->getRelation(Models\DbtMoActionRelations::target),
        );
    }

    public async function testLazyLoading(): Awaitable<void> {
        $db = await self::seed();
        $comment = await Models\DbtMoAction::query($db)
            ->latest(#id)
            ->firstOrFail();
        $post = await $comment->targetRelation()
            ->constrain(shape(
                'user' => (Models\DbtMoUserQuery $query) ==>
                    $query->withoutGlobalScopes(),
            ))
            ->getResults();

        self::assertNotNull($post);
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $post = await Models\DbtMoUser::create(shape(), $db);
        await (new Models\DbtMoAction($db))->targetRelation()
            ->associate(new Models\DbtMoActionTargetUser($post))
            ->save();
        $post = await Models\DbtMoUser::create(shape(), $db);
        await $post->delete();
        await (new Models\DbtMoAction($db))->targetRelation()
            ->associate(new Models\DbtMoActionTargetUser($post))
            ->save();
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_global_scopes_test(
): Awaitable<void> {
    await (new EloquentMorphToGlobalScopesTest())->run();
}
