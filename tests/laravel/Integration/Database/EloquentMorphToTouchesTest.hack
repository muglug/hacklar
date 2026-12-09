namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphToTouchesTest.php.
 *
 * The post and comment are the fixtures DbtMoPost and DbtMoAttachment
 * (whose attachable morphTo has nullable columns and no timestamps) over
 * an in-memory SQLite database. The comment's $touches is the fixture's
 * touches option, and the query log is the connection's.
 *
 * Hack-forced difference: the generated insert reads back the new key
 * (last_insert_rowid()) and the stored row, so saving a new model issues
 * two SELECTs after its INSERT, and the touch saves the loaded post,
 * which reads its row back; the counts below are the upstream counts plus
 * those reads.
 */
final class EloquentMorphToTouchesTest extends TestCase {
    public async function testNotNull(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtMoPost::create($db, shape());
        $post = await Models\DbtMoPost::query($db)->firstOrFail();
        $comment = (new Models\DbtMoAttachment($db))->attachableRelation()
            ->associate(new Models\DbtMoAttachmentAttachablePost($post));

        $db->enableQueryLog();
        await $comment->save();

        // The insert and its two reads, then the parent's touch update and
        // its read back.
        self::assertCount(5, $db->getQueryLog());
        self::assertStringStartsWith(
            'UPDATE `dbt_mo_posts`',
            $db->getQueryLog()[3]['query'],
        );
    }

    public async function testNull(): Awaitable<void> {
        $db = await integration_database();
        $db->enableQueryLog();
        await Models\DbtMoAttachment::create($db, shape());

        // The insert and its two reads; no parent to touch.
        self::assertCount(3, $db->getQueryLog());
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_touches_test(
): Awaitable<void> {
    await (new EloquentMorphToTouchesTest())->run();
}
