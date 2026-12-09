namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphOneIsTest.php.
 *
 * The post and attachment are the fixtures DbtMoPost and DbtMoAttachment
 * over an in-memory SQLite database; the morphOne is
 * DbtMoPost::attachmentRelation(). is() takes the related model type, so
 * the candidate is a DbtMoAttachment or null.
 *
 * Left out:
 * - testChildIsNotModelWithAnotherTable: generated models fix their table.
 */
final class EloquentMorphOneIsTest extends TestCase {
    public async function testChildIsNotNull(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\DbtMoPost::query($db)->firstOrFail();

        self::assertFalse($parent->attachmentRelation()->is(null));
        self::assertTrue($parent->attachmentRelation()->isNot(null));
    }

    public async function testChildIsModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\DbtMoPost::query($db)->firstOrFail();
        $child = await Models\DbtMoAttachment::query($db)->firstOrFail();

        self::assertTrue($parent->attachmentRelation()->is($child));
        self::assertFalse($parent->attachmentRelation()->isNot($child));
    }

    public async function testChildIsNotAnotherModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\DbtMoPost::query($db)->firstOrFail();
        $child = new Models\DbtMoAttachment($db);
        $child->id = 2;

        self::assertFalse($parent->attachmentRelation()->is($child));
        self::assertTrue($parent->attachmentRelation()->isNot($child));
    }

    public async function testNullChildIsNotModel(): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\DbtMoPost::query($db)->firstOrFail();
        $child = await Models\DbtMoAttachment::query($db)->firstOrFail();
        $child->attachable_type = null;
        $child->attachable_id = null;

        self::assertFalse($parent->attachmentRelation()->is($child));
        self::assertTrue($parent->attachmentRelation()->isNot($child));
    }

    public async function testChildIsNotModelWithAnotherConnection(
    ): Awaitable<void> {
        $db = await self::seed();
        $parent = await Models\DbtMoPost::query($db)->firstOrFail();
        $child = await Models\DbtMoAttachment::query($db)->firstOrFail();
        $child->setConnection('foo');

        self::assertFalse($parent->attachmentRelation()->is($child));
        self::assertTrue($parent->attachmentRelation()->isNot($child));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $connections = new DatabaseManager();
        $connections->add('default', $db, null);
        $connections->add('foo', await SQLiteConnector::open(':memory:'), null);
        Model::setConnectionResolver($connections);
        $post = await Models\DbtMoPost::create(shape(), $db);
        await $post->attachmentRelation()->create(shape());
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_one_is_test(
): Awaitable<void> {
    await (new EloquentMorphOneIsTest())->run();
}
