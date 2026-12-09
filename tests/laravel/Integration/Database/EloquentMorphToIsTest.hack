namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphToIsTest.php.
 *
 * The post and comment are the fixtures DbtMoPost and DbtMoComment over an
 * in-memory SQLite database; the morphTo is
 * DbtMoComment::commentableRelation(), whose targets are the generated
 * DbtMoCommentCommentable wrappers, so a candidate post is wrapped in
 * DbtMoCommentCommentablePost.
 *
 * Left out:
 * - testParentIsNotModelWithAnotherTable: generated models fix their table.
 */
final class EloquentMorphToIsTest extends TestCase {
    public async function testParentIsNotNull(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\DbtMoComment::query($db)->firstOrFail();

        self::assertFalse($child->commentableRelation()->is(null));
        self::assertTrue($child->commentableRelation()->isNot(null));
    }

    public async function testParentIsModel(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\DbtMoComment::query($db)->firstOrFail();
        $parent =
            self::target(await Models\DbtMoPost::query($db)->firstOrFail());

        self::assertTrue($child->commentableRelation()->is($parent));
        self::assertFalse($child->commentableRelation()->isNot($parent));
    }

    public async function testParentIsNotAnotherModel(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\DbtMoComment::query($db)->firstOrFail();
        $post = new Models\DbtMoPost($db);
        $post->id = 2;
        $parent = self::target($post);

        self::assertFalse($child->commentableRelation()->is($parent));
        self::assertTrue($child->commentableRelation()->isNot($parent));
    }

    public async function testNullParentIsNotModel(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\DbtMoComment::query($db)->firstOrFail();
        $child->commentableRelation()->dissociate();
        $parent =
            self::target(await Models\DbtMoPost::query($db)->firstOrFail());

        self::assertFalse($child->commentableRelation()->is($parent));
        self::assertTrue($child->commentableRelation()->isNot($parent));
    }

    public async function testParentIsNotModelWithAnotherConnection(
    ): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\DbtMoComment::query($db)->firstOrFail();
        $post = await Models\DbtMoPost::query($db)->firstOrFail();
        $post->setConnection('foo');
        $parent = self::target($post);

        self::assertFalse($child->commentableRelation()->is($parent));
        self::assertTrue($child->commentableRelation()->isNot($parent));
    }

    private static function target(
        Models\DbtMoPost $post,
    ): Models\DbtMoCommentCommentablePost {
        return new Models\DbtMoCommentCommentablePost($post);
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $connections = new DatabaseManager();
        $connections->add('default', $db, null);
        $connections->add('foo', await SQLiteConnector::open(':memory:'), null);
        Model::setConnectionResolver($connections);
        $post = await Models\DbtMoPost::create($db, shape());
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(self::target($post))
            ->save();
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_is_test(
): Awaitable<void> {
    await (new EloquentMorphToIsTest())->run();
}
