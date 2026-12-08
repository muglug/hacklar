namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentTouchParentWithGlobalScopeTest.php.
 *
 * Post and Comment become the fixtures DbtTouchPost and DbtTouchComment
 * over an in-memory SQLite database; the comment touches its post, and
 * the post's "age" global scope joins the comments.
 */
final class EloquentTouchParentWithGlobalScopeTest extends TestCase {
    public async function testBasicCreateAndRetrieve(): Awaitable<void> {
        $db = await integration_database();
        Models\DbtTouchPost::addGlobalScope(
            'age',
            $builder ==> {
                $builder->join(
                    Models\DbtTouchComment::query($db),
                    $join ==> $join->on(#id, #post_id),
                );
            },
        );
        $post = await Models\DbtTouchPost::create(
            $db,
            shape('title' => 'x', 'updated_at' => '2016-10-10 10:10:10'),
        );

        self::assertSame(
            '2016-10-10 10:10:10',
            (await $post->fresh())?->updated_at,
        );

        await $post->comments()->create(shape('title' => 'y'));

        self::assertNotSame(
            '2016-10-10 10:10:10',
            (await $post->fresh())?->updated_at,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_touch_parent_with_global_scope_test(
): Awaitable<void> {
    await (new EloquentTouchParentWithGlobalScopeTest())->run();
}
