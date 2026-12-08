namespace App;

use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\Json\JsonResource;

// The JSON form of a user for GET /users/{id}: the user's columns, unwrapped,
// as Laravel's `public static $wrap = null` would leave them.
final class UserResource extends JsonResource {
    const type TResource = Models\Users;

    <<__Override>>
    public function toArray(Request $_request): dict<string, mixed> {
        return Shapes::toDict($this->resource->toRow());
    }

    <<__Override>>
    public function wrapper(): ?string {
        return null;
    }
}
