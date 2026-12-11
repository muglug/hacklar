namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use namespace App\Models;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\{
    JsonApiResource,
    RelationResolverValue,
};

final class UserResource extends JsonApiResource {
    const type TResource = Models\DbtJaUser;

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return dict[
            'name' => $this->resource->name,
            'email' => $this->resource->email,
        ];
    }

    <<__Override>>
    public function toRelationships(
        Request $request,
    ): KeyedContainer<string, ?RelationResolverValue> {
        return dict[
            'comments' => null,
            'profile' => null,
            'posts' => null,
            'teams' => null,
        ];
    }
}
