namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use namespace App\Models;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\{
    JsonApiResource,
    RelationResolverValue,
};

/* HAKANA_IGNORE[UnusedClass] Named by the fixture model's UseResource attribute. */
final class ProfileResource extends JsonApiResource {
    const type TResource = Models\DbtJaProfile;

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return vec['timezone', 'date_of_birth'];
    }

    <<__Override>>
    public function toRelationships(
        Request $request,
    ): KeyedContainer<string, ?RelationResolverValue> {
        return dict['user' => UserResource::class];
    }
}
