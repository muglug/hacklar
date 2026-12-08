namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Direction;
use type Hacklar\Test\Laravel\Integration\Database\EloquentMorphLazyEagerLoadingTest
;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneOfManyTest.php
 * (the relation-name cases).
 *
 * Hack-forced differences:
 * - The user is the generated Users, whose topPost relation is a
 *   one-of-many over Posts by rating, on the in-memory SQLite fixture of
 *   EloquentMorphLazyEagerLoadingTest.
 * - Laravel guesses the relation name from the calling method through the
 *   backtrace. Hack has no backtrace reflection, so the generated relations
 *   pass their method name to ofMany(), and a relation built without a name
 *   falls back to the related table, as Laravel does inside a closure.
 *
 * Left out: the query-shape, aggregate and eager-load cases, which the
 * one-of-many integration tests cover through the generated relations, and
 * resolveRelationUsing, which is a dynamic relation.
 */
final class DatabaseEloquentHasOneOfManyTest extends TestCase {
    public async function testItGuessesRelationName(): Awaitable<void> {
        $db = await EloquentMorphLazyEagerLoadingTest::database();
        $user = await Models\Users::query($db)->firstOrFail();
        self::assertSame('topPost', $user->topPost()->getRelationName());
    }

    public async function testItUsesTheTableNameWithoutARelationName(
    ): Awaitable<void> {
        $db = await EloquentMorphLazyEagerLoadingTest::database();
        $user = await Models\Users::query($db)->firstOrFail();
        self::assertSame(
            'posts_of_many',
            $user->topPost()->ofMany(#id, Direction::DESC)->getRelationName(),
        );
    }

    public async function testRelationNameCanBeSet(): Awaitable<void> {
        $db = await EloquentMorphLazyEagerLoadingTest::database();
        $user = await Models\Users::query($db)->firstOrFail();

        $relation = $user->topPost()->ofMany(#id, Direction::DESC, 'foo');
        self::assertSame('foo', $relation->getRelationName());

        $relation = $user->topPost()->latestOfMany(#id, 'bar');
        self::assertSame('bar', $relation->getRelationName());

        $relation = $user->topPost()->oldestOfMany(#id, 'baz');
        self::assertSame('baz', $relation->getRelationName());
    }

    public async function testNamedRelationStillResolves(): Awaitable<void> {
        $db = await EloquentMorphLazyEagerLoadingTest::database();
        $user = await Models\Users::query($db)->firstOrFail();
        $post = await $user->topPost()
            ->latestOfMany(#id, 'latest_post')
            ->getResults();
        self::assertSame(1, $post?->id);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_one_of_many_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasOneOfManyTest())->run();
}
