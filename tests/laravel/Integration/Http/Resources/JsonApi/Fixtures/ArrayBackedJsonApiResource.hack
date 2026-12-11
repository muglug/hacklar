namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures;

use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\JsonApiResource;

// Wraps a dict; TResource stays mixed, since a dict type is not
// enforceable at runtime.
final class ArrayBackedJsonApiResource extends JsonApiResource {
    private static function item(mixed $resource, string $key): mixed {
        return ($resource as KeyedContainer<_, _>)[$key] ?? null;
    }

    <<__Override>>
    public function toId(Request $request): ?arraykey {
        return (string)(self::item($this->resource, 'id') as arraykey);
    }

    <<__Override>>
    public function toType(Request $request): ?string {
        return 'things';
    }

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        return dict['name' => self::item($this->resource, 'name')];
    }
}
