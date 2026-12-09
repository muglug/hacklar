namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Illuminate\Database\Connection;

/**
 * The comments, posts, videos and users most ported morph tests seed: a
 * user, a post belonging to it, a video, and a comment on each of the
 * post and the video, in that order.
 */
async function morph_comments_database(): Awaitable<Connection> {
    $db = await integration_database();
    $user = await Models\DbtMoUser::create($db, shape());
    $post = new Models\DbtMoPost($db);
    await $post->user()->associate($user)->save();
    $video = await Models\DbtMoVideo::create($db, shape());
    await (new Models\DbtMoComment($db))->commentableRelation()
        ->associate(new Models\DbtMoCommentCommentablePost($post))
        ->save();
    await (new Models\DbtMoComment($db))->commentableRelation()
        ->associate(new Models\DbtMoCommentCommentableVideo($video))
        ->save();
    return $db;
}

function morph_post(
    ?Models\DbtMoCommentCommentable $target,
): ?Models\DbtMoPost {
    return
        $target is Models\DbtMoCommentCommentablePost ? $target->model : null;
}

function morph_video(
    ?Models\DbtMoCommentCommentable $target,
): ?Models\DbtMoVideo {
    return
        $target is Models\DbtMoCommentCommentableVideo ? $target->model : null;
}
