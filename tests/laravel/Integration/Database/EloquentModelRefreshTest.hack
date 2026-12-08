namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Comparison;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelRefreshTest.php.
 *
 * Post becomes the soft-deleting fixture DbtRefreshPost over an in-memory
 * SQLite database, with the "age" global scope registered in setUp().
 * AsPivotPost's self-referencing children() becomes the fixture's
 * belongs_to_many "children" over dbt_post_posts.
 *
 * Hack-forced differences:
 * - whereKey() takes the key value; Laravel also takes the model.
 */
final class EloquentModelRefreshTest extends TestCase {
    private static bool $scoped = false;

    <<__Override>>
    protected function setUp(): void {
        if (self::$scoped) return;
        self::$scoped = true;
        Models\DbtRefreshPost::addGlobalScope(
            'age',
            $query ==> {
                $query->where(#title, 'mohamed', Comparison::NE);
            },
        );
    }

    public async function testItRefreshesModelExcludedByGlobalScope(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtRefreshPost::create(
            $db,
            shape('title' => 'mohamed'),
        );

        await $post->refresh();

        self::assertSame('mohamed', $post->title);
    }

    public async function testItRefreshesASoftDeletedModel(): Awaitable<void> {
        $db = await integration_database();
        $post =
            await Models\DbtRefreshPost::create($db, shape('title' => 'said'));

        await (await Models\DbtRefreshPost::query($db)->findOrFail($post->id))
            ->delete();

        self::assertFalse($post->trashed());

        await $post->refresh();

        self::assertTrue($post->trashed());
    }

    public async function testItSyncsOriginalOnRefresh(): Awaitable<void> {
        $db = await integration_database();
        $post =
            await Models\DbtRefreshPost::create($db, shape('title' => 'pat'));

        await (await Models\DbtRefreshPost::query($db)->findOrFail($post->id))
            ->update(shape('title' => 'patrick'));

        await $post->refresh();

        self::assertEmpty($post->getDirty());
        self::assertSame('patrick', $post->getOriginal(#title));
    }

    public async function testItDoesNotSyncPreviousOnRefresh(
    ): Awaitable<void> {
        $db = await integration_database();
        $post =
            await Models\DbtRefreshPost::create($db, shape('title' => 'pat'));

        await (await Models\DbtRefreshPost::query($db)->findOrFail($post->id))
            ->update(shape('title' => 'patrick'));

        await $post->refresh();

        self::assertEmpty($post->getDirty());
        self::assertEmpty($post->getPrevious());
    }

    public async function testItRefreshesModelForUpdate(): Awaitable<void> {
        $db = await integration_database();
        $post =
            await Models\DbtRefreshPost::create($db, shape('title' => 'pat'));

        await Models\DbtRefreshPost::query($db)
            ->whereKey($post->id)
            ->update(shape('title' => 'patrick'));

        await $db->transaction(async $_ ==> {
            self::assertSame($post, await $post->refreshForUpdate());
        });

        self::assertSame('patrick', $post->title);
        self::assertEmpty($post->getDirty());
        self::assertSame('patrick', $post->getOriginal(#title));
    }

    public async function testAsPivot(): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtRefreshPost::create(
            $db,
            shape('title' => 'parent'),
        );
        $child =
            await Models\DbtRefreshPost::create($db, shape('title' => 'child'));

        await $post->children()->attach($db, keyset[$child->id]);

        $children = await $post->children()->getResults();
        self::assertCount(1, $children);

        await $children[0]->refresh();
        self::assertSame('child', $children[0]->title);
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_refresh_test(
): Awaitable<void> {
    await (new EloquentModelRefreshTest())->run();
}
