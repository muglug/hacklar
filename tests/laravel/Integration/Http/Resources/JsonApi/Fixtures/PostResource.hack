namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use namespace App\Models;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\{
    JsonApiResource,
    RelationResolverValue,
};

// The attributes are named, so they are read from the model.
final class PostResource extends JsonApiResource {
    const type TResource = Models\DbtJaPost;

    public static int $commentsResolutionCount = 0;

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return vec['title', 'content'];
    }

    <<__Override>>
    public function toRelationships(
        Request $request,
    ): KeyedContainer<string, ?RelationResolverValue> {
        return dict[
            'author' => AuthorResource::class,
            'comments' => (mixed $_) ==> {
                static::$commentsResolutionCount++;
                return CommentResource::collection(
                    \HH\Lib\Vec\filter(
                        $this->resource->getRelation(#comments),
                        $comment ==> $comment->content !== 'private',
                    ),
                );
            },
        ];
    }
}
