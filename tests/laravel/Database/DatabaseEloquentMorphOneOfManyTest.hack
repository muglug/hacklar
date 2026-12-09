namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentMorphOneOfManyTest.php.
 *
 * The products, states and comments are the fixtures DbtOomProduct,
 * DbtOomState and DbtOomComment over an in-memory SQLite database.
 * current_state, latestReply and topReply are morph_one relations with an
 * order_by option, which the generator turns into Laravel's ofMany():
 * their existence queries and counts see only each parent's winning child
 * of the relation's morph type.
 *
 * Hack-forced differences:
 * - $product->current_state is currentState(), which loads the relation.
 * - withWhereHas() and withWhereRelation() take the constraint once for
 *   the existence check; the eager load is the label's constrain().
 * - The morph type is the alias 'product', not the class name.
 * - withExists('current_state') reads back with getAggregate().
 *
 * Left out:
 * - testEagerLoadingAppliesConstraintsToInnerJoinSubQuery: it asserts
 *   Laravel's MAX() inner-join SQL; the winner here is a ranked subquery.
 * - testWithExistsWithConstraintsInJoinSubSelect: ofMany()'s constraint
 *   closure has no generator option.
 */
final class DatabaseEloquentMorphOneOfManyTest extends TestCase {
    public async function testReceivingModel(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        await $product->statesRelation()->create(shape('state' => 'draft'));
        await $product->statesRelation()->create(shape('state' => 'active'));

        $current = await $product->currentState();
        self::assertNotNull($current);
        self::assertSame('active', $current?->state);
    }

    public async function testMorphType(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        await $product->statesRelation()->create(shape('state' => 'draft'));
        await $product->statesRelation()->create(shape('state' => 'active'));
        $state = $product->statesRelation()->make(shape('state' => 'foo'));
        $state->stateful_type = 'bar';
        await $state->save();

        $current = await $product->currentState();
        self::assertNotNull($current);
        self::assertSame('active', $current?->state);
        self::assertTrue(
            await Models\DbtOomProduct::query($db)
                ->whereHas(
                    Models\DbtOomProductRelations::currentState,
                    $q ==> $q->where(#state, 'active'),
                )
                ->exists(),
        );
    }

    public async function testForceCreateMorphType(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        $state = await $product->statesRelation()
            ->forceCreate(shape('state' => 'active'));

        self::assertNotNull($state);
        self::assertSame(
            'product',
            (await $product->currentState())?->stateful_type,
        );
    }

    public async function testExists(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        $previousState = await $product->statesRelation()
            ->create(shape('state' => 'draft'));
        $currentState = await $product->statesRelation()
            ->create(shape('state' => 'active'));

        self::assertFalse(
            await Models\DbtOomProduct::query($db)
                ->whereHas(
                    Models\DbtOomProductRelations::currentState,
                    $q ==> $q->whereKey($previousState->id),
                )
                ->exists(),
        );
        self::assertTrue(
            await Models\DbtOomProduct::query($db)
                ->whereHas(
                    Models\DbtOomProductRelations::currentState,
                    $q ==> $q->whereKey($currentState->id),
                )
                ->exists(),
        );
    }

    public async function testWithWhereHas(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        $previousState = await $product->statesRelation()
            ->create(shape('state' => 'draft'));
        $currentState = await $product->statesRelation()
            ->create(shape('state' => 'active'));

        self::assertFalse(
            await Models\DbtOomProduct::query($db)
                ->withWhereHas(
                    Models\DbtOomProductRelations::currentState,
                    $q ==> $q->whereKey($previousState->id),
                )
                ->exists(),
        );
        $found = await Models\DbtOomProduct::query($db)
            ->withWhereHas(
                Models\DbtOomProductRelations::currentState,
                $q ==> $q->whereKey($currentState->id),
            )
            ->get();
        self::assertCount(1, $found);
        self::assertTrue(
            $found[0]->relationLoaded(
                Models\DbtOomProductRelations::currentState,
            ),
        );
        self::assertSame(
            $currentState->state,
            $found[0]->getRelation(Models\DbtOomProductRelations::currentState)
                ?->state,
        );
    }

    public async function testWithWhereRelation(): Awaitable<void> {
        $db = await integration_database();
        $product = await Models\DbtOomProduct::create($db, shape());
        $currentState = await $product->statesRelation()
            ->create(shape('state' => 'active'));

        self::assertTrue(
            await Models\DbtOomProduct::query($db)
                ->withWhereRelation(
                    Models\DbtOomProductRelations::currentState,
                    #state,
                    'active',
                )
                ->exists(),
        );
        $found = await Models\DbtOomProduct::query($db)
            ->withWhereRelation(
                Models\DbtOomProductRelations::currentState,
                #state,
                'active',
            )
            ->get();
        self::assertCount(1, $found);
        self::assertTrue(
            $found[0]->relationLoaded(
                Models\DbtOomProductRelations::currentState,
            ),
        );
        self::assertSame(
            $currentState->state,
            $found[0]->getRelation(Models\DbtOomProductRelations::currentState)
                ?->state,
        );
    }

    public async function testWithExists(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtOomProduct::create($db, shape());
        $exists = Models\DbtOomProductRelations::currentState->exists();

        $product = await Models\DbtOomProduct::query($db)
            ->withExists(Models\DbtOomProductRelations::currentState)
            ->firstOrFail();
        self::assertFalse($product->getAggregate($exists));

        await $product->statesRelation()->create(shape('state' => 'draft'));
        $product = await Models\DbtOomProduct::query($db)
            ->withExists(Models\DbtOomProductRelations::currentState)
            ->firstOrFail();
        self::assertTrue($product->getAggregate($exists));
    }

    public async function testExistenceQueriesOnSelfReferencingRelation(
    ): Awaitable<void> {
        $db = await integration_database();
        $first = await Models\DbtOomComment::create($db, shape());
        $second = await Models\DbtOomComment::create($db, shape());
        await $first->repliesRelation()->create(shape('score' => 5));
        await $first->repliesRelation()->create(shape('score' => 3));
        await $second->repliesRelation()->create(shape('score' => 1));

        self::assertSame(
            vec[$first->id, $second->id],
            await Models\DbtOomComment::query($db)
                ->has(Models\DbtOomCommentRelations::latestReply)
                ->pluck(#id),
        );
        self::assertSame(
            vec[$first->id],
            await Models\DbtOomComment::query($db)
                ->whereHas(
                    Models\DbtOomCommentRelations::topReply,
                    $q ==> $q->where(#score, 5),
                )
                ->pluck(#id),
        );
        $count = Models\DbtOomCommentRelations::latestReply->count();
        self::assertSame(
            vec[1, 1, 0, 0, 0],
            Vec\map(
                await Models\DbtOomComment::query($db)
                    ->withAggregate($count)
                    ->orderBy(#id)
                    ->get(),
                $comment ==> $comment->getAggregate($count),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_morph_one_of_many_test(
): Awaitable<void> {
    await (new DatabaseEloquentMorphOneOfManyTest())->run();
}
