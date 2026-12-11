namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use namespace App\Models;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\JsonApiResource;

final class UserWithArrayRelationshipResource extends JsonApiResource {
    const type TResource = Models\DbtJaUser;

    <<__Override>>
    public function toType(Request $request): ?string {
        return 'users';
    }

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return dict[
            'name' => $this->resource->name,
            'email' => $this->resource->email,
        ];
    }
}
