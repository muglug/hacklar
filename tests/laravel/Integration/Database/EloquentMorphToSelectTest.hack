namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphToSelectTest.php.
 *
 * The posts and comments are the fixtures DbtMoPost and DbtMoComment over
 * an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - with('commentable:id') and the closure forms are the morphTo label's
 *   per-alias constraint on the post query.
 * - selectSub() takes a built query instead of a closure.
 * - Raw attributes hold the driver's strings, so the expected id is '1'.
 * - The lazy load constrains the generated post lookup the same way,
 *   through commentableRelation()->constrain().
 */
final class EloquentMorphToSelectTest extends TestCase {
    public async function testSelect(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::constrained($q ==> $q->select(#id)))
            ->get();

        self::assertEquals(dict['id' => '1'], self::attributes($comments[0]));
    }

    public async function testSelectRaw(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::constrained($q ==> $q->selectRaw(Sql::raw('id'))))
            ->get();

        self::assertEquals(dict['id' => '1'], self::attributes($comments[0]));
    }

    public async function testSelectSub(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::constrained(
                $q ==> $q->selectSub(
                    Models\DbtMoPost::query($db)->select(#id)->getQuery(),
                    'id',
                ),
            ))
            ->get();

        self::assertEquals(dict['id' => '1'], self::attributes($comments[0]));
    }

    public async function testAddSelect(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::constrained($q ==> $q->addSelect(#id)))
            ->get();

        self::assertEquals(dict['id' => '1'], self::attributes($comments[0]));
    }

    public async function testLazyLoading(): Awaitable<void> {
        $db = await self::seed();
        $comment = await Models\DbtMoComment::query($db)->firstOrFail();
        $post = morph_post(
            await $comment->commentableRelation()
                ->constrain(shape(
                    'post' => (Models\DbtMoPostQuery $q) ==> $q->select(#id),
                ))
                ->getResults(),
        );

        self::assertEquals(dict['id' => '1'], $post?->getAttributes());
    }

    private static function constrained(
        (function(Models\DbtMoPostQuery): mixed) $callback,
    ): \Hacklar\EagerLoad<Models\DbtMoComment> {
        return Models\DbtMoCommentRelations::commentable->constrain(shape(
            'post' => $callback,
        ));
    }

    private static function attributes(
        Models\DbtMoComment $comment,
    ): ?\HackCompat\RawRow {
        return morph_post(
            $comment->getRelation(Models\DbtMoCommentRelations::commentable),
        )?->getAttributes();
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $post = await Models\DbtMoPost::create($db, shape());
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post))
            ->save();
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_select_test(
): Awaitable<void> {
    await (new EloquentMorphToSelectTest())->run();
}
