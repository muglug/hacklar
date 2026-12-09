namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentCollectionLoadCountTest.php.
 *
 * The posts, comments and likes tables become the fixtures DbtLcPost,
 * DbtLcComment and DbtLcLike over an in-memory SQLite database; Post's
 * $attributes default for some_default_value is the column's default.
 *
 * Hack-forced differences:
 * - loadCount() takes relation labels, and comments_count is read with
 *   getAggregate() on the label's count(), an int, where Laravel reads the
 *   attribute and casts it to a string.
 * - The getOriginal('comments_count') check is left out: aggregates are
 *   kept apart from the model's attributes, so they have no original.
 * - Post::all()->each->delete() is a loop over the models, and $posts[0]
 *   is offsetGet(0), as Hack indexes only its own containers.
 */
final class EloquentCollectionLoadCountTest extends TestCase {
    public async function testLoadCount(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::all($db);

        $db->enableQueryLog();

        await $posts->loadCount(Models\DbtLcPost::relation(#comments));

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(2, self::comments($posts->offsetGet(0)));
        self::assertSame(0, self::comments($posts->offsetGet(1)));
    }

    public async function testLoadCountWithSameModels(): Awaitable<void> {
        $db = await self::seed();
        $posts = (await self::all($db))
            ->push(await Models\DbtLcPost::query($db)->firstOrFail());

        $db->enableQueryLog();

        await $posts->loadCount(Models\DbtLcPost::relation(#comments));

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(2, self::comments($posts->offsetGet(0)));
        self::assertSame(0, self::comments($posts->offsetGet(1)));
        self::assertSame(2, self::comments($posts->offsetGet(2)));
    }

    public async function testLoadCountOnDeletedModels(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::all($db);
        foreach ($posts as $post)
            await $post->delete();

        $db->enableQueryLog();

        await $posts->loadCount(Models\DbtLcPost::relation(#comments));

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(2, self::comments($posts->offsetGet(0)));
        self::assertSame(0, self::comments($posts->offsetGet(1)));
    }

    public async function testLoadCountWithArrayOfRelations(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::all($db);

        $db->enableQueryLog();

        await $posts->loadCount(
            Models\DbtLcPost::relation(#comments),
            Models\DbtLcPost::relation(#likes),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(2, self::comments($posts->offsetGet(0)));
        self::assertSame(1, self::likes($posts->offsetGet(0)));
        self::assertSame(0, self::comments($posts->offsetGet(1)));
        self::assertSame(0, self::likes($posts->offsetGet(1)));
    }

    public async function testLoadCountDoesNotOverrideAttributesWithDefaultValue(
    ): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtLcPost::query($db)->firstOrFail();
        $post->some_default_value = 200;

        await (new EloquentCollection(vec[$post]))
            ->loadCount(Models\DbtLcPost::relation(#comments));

        self::assertSame(200, $post->some_default_value);
        self::assertSame(2, self::comments($post));
    }

    private static function comments(Models\DbtLcPost $post): int {
        return
            $post->getAggregate(Models\DbtLcPost::relation(#comments)->count());
    }

    private static function likes(Models\DbtLcPost $post): int {
        return $post->getAggregate(Models\DbtLcPost::relation(#likes)->count());
    }

    private static async function all(
        Connection $db,
    ): Awaitable<EloquentCollection<Models\DbtLcPost>> {
        return new EloquentCollection(
            await Models\DbtLcPost::query($db)->orderBy(#id)->get(),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $post = await Models\DbtLcPost::create(shape(), $db);
        await $post->comments()->saveMany(vec[
            new Models\DbtLcComment($db),
            new Models\DbtLcComment($db),
        ]);
        await $post->likes()->save(new Models\DbtLcLike($db));
        await Models\DbtLcPost::create(shape(), $db);
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_collection_load_count_test(
): Awaitable<void> {
    await (new EloquentCollectionLoadCountTest())->run();
}
