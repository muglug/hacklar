namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use namespace App\Models;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\{
    JsonApiResource,
    RelationResolverValue,
};

final class CommentResource extends JsonApiResource {
    const type TResource = Models\DbtJaComment;

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return vec['content'];
    }

    <<__Override>>
    public function toRelationships(
        Request $request,
    ): KeyedContainer<string, ?RelationResolverValue> {
        return dict['post' => null, 'commenter' => UserResource::class];
    }
}
