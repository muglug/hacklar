namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphConstrainTest.php.
 *
 * The posts, videos and comments are the fixtures DbtMcPost, DbtMcVideo
 * and DbtMcComment over an in-memory SQLite database. constrain() is the
 * morphTo label's, keyed by morph alias. The morph map is always the
 * generated aliases, so the class and morph-map cases are one case.
 *
 * Hack-forced difference: boolean columns are typed int, so a visible
 * post reads 1.
 */
final class EloquentMorphConstrainTest extends TestCase {
    public async function testMorphConstraints(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMcComment::query($db)
            ->with(
                Models\DbtMcCommentRelations::commentable->constrain(shape(
                    'post' => (Models\DbtMcPostQuery $query) ==>
                        $query->where(#post_visible, 1),
                    'video' => (Models\DbtMcVideoQuery $query) ==>
                        $query->where(#video_visible, 1),
                )),
            )
            ->orderBy(#id)
            ->get();

        $first = $comments[0]->getRelation(
            Models\DbtMcCommentRelations::commentable,
        );
        invariant($first is Models\DbtMcCommentCommentablePost, 'post');
        self::assertSame(1, $first->model->post_visible);
        self::assertNull(
            $comments[1]->getRelation(
                Models\DbtMcCommentRelations::commentable,
            ),
        );
        $third = $comments[2]->getRelation(
            Models\DbtMcCommentRelations::commentable,
        );
        invariant($third is Models\DbtMcCommentCommentableVideo, 'video');
        self::assertSame(1, $third->model->video_visible);
        self::assertNull(
            $comments[3]->getRelation(
                Models\DbtMcCommentRelations::commentable,
            ),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        foreach (vec[1, 0] as $visible) {
            $post = await Models\DbtMcPost::create(
                $db,
                shape('post_visible' => $visible),
            );
            await (new Models\DbtMcComment($db))->commentableRelation()
                ->associate(new Models\DbtMcCommentCommentablePost($post))
                ->save();
        }
        foreach (vec[1, 0] as $visible) {
            $video = await Models\DbtMcVideo::create(
                $db,
                shape('video_visible' => $visible),
            );
            await (new Models\DbtMcComment($db))->commentableRelation()
                ->associate(new Models\DbtMcCommentCommentableVideo($video))
                ->save();
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_constrain_test(
): Awaitable<void> {
    await (new EloquentMorphConstrainTest())->run();
}
