namespace Illuminate\Http\Resources;

use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Http\Resources\Json\JsonResource;

/**
 * Laravel's delegation from a resource to the value it wraps, without the
 * magic: the route key methods are explicit, and the ArrayAccess,
 * __get, __isset, __unset and __call forwarding (with Macroable) are not
 * ported. Read the wrapped value through the typed $this->resource.
 */
trait DelegatesToResource {
    // Get the value of the resource's route key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRouteKey(): mixed {
        $resource = ($this as JsonResource)->resource;
        invariant(
            $resource is Model<_, _, _, _, _>,
            'Only model resources have route keys',
        );
        return $resource->getRouteKey();
    }

    // Get the route key for the resource.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRouteKeyName(): string {
        $resource = ($this as JsonResource)->resource;
        invariant(
            $resource is Model<_, _, _, _, _>,
            'Only model resources have route keys',
        );
        return $resource->getRouteKeyName();
    }

    // Resources may not be resolved from route bindings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveRouteBinding(
        mixed $value,
        ?string $field = null,
    ): noreturn {
        throw new \Exception(
            'Resources may not be implicitly resolved from route bindings.',
        );
    }

    // Resources may not be resolved from child route bindings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveChildRouteBinding(
        string $childType,
        mixed $value,
        ?string $field = null,
    ): noreturn {
        throw new \Exception(
            'Resources may not be implicitly resolved from child route bindings.',
        );
    }
}
