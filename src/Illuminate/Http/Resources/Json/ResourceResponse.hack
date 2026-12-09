namespace Illuminate\Http\Resources\Json;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Support\Responsable;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Support\Collection;

/* HAKANA_IGNORE[MissingFinalOrAbstract] PaginatedResourceResponse extends this. */
class ResourceResponse implements Responsable {
    public function __construct(public JsonResource $resource) {}

    // Create an HTTP response that represents the object.
    public function toResponse(Request $request): JsonResponse {
        $response = new JsonResponse(
            $this->wrap(
                $this->resource->resolve($request),
                $this->resource->with($request),
                $this->resource->additional,
            ),
            $this->calculateStatus(),
            dict[],
            $this->resource->jsonOptions(),
        );
        $response->original = $this->resource->resource;
        $this->resource->withResponse($request, $response);
        return $response;
    }

    // Wrap the given data if necessary.
    protected function wrap(
        mixed $data,
        dict<arraykey, mixed> $with = dict[],
        dict<arraykey, mixed> $additional = dict[],
    ): KeyedContainer<arraykey, mixed> {
        if ($data is Collection<_, _>) $data = $data->all();
        invariant(
            $data is KeyedContainer<_, _>,
            'Resource data must be an array',
        );
        $wrapper = $this->wrapper();
        $wrapped = $data;
        if (
            $this->haveDefaultWrapperAndDataIsUnwrapped($data) ||
            $this->haveAdditionalInformationAndDataIsUnwrapped(
                $data,
                $with,
                $additional,
            )
        ) {
            $wrapped = dict[($wrapper ?? 'data') => $data];
        }
        if (C\is_empty($with) && C\is_empty($additional) && $wrapped is vec<_>)
            return $wrapped;
        return self::mergeRecursive(
            self::mergeRecursive($wrapped, $with),
            $additional,
        );
    }

    // Determine if we have a default wrapper and the given data is
    // unwrapped.
    protected function haveDefaultWrapperAndDataIsUnwrapped(
        KeyedContainer<arraykey, mixed> $data,
    ): bool {
        $wrapper = $this->wrapper();
        if ($this->resource->forcesWrapping()) return $wrapper is nonnull;
        return $wrapper is nonnull &&
            $wrapper !== '' &&
            !C\contains_key($data, $wrapper);
    }

    // Determine if "with" data has been added and our data is unwrapped.
    protected function haveAdditionalInformationAndDataIsUnwrapped(
        KeyedContainer<arraykey, mixed> $data,
        dict<arraykey, mixed> $with,
        dict<arraykey, mixed> $additional,
    ): bool {
        $wrapper = $this->wrapper();
        return (!C\is_empty($with) || !C\is_empty($additional)) &&
            (
                $wrapper is null ||
                $wrapper === '' ||
                !C\contains_key($data, $wrapper)
            );
    }

    // Get the default data wrapper for the resource.
    protected function wrapper(): ?string {
        return $this->resource->wrapper();
    }

    // Calculate the appropriate status code for the response.
    protected function calculateStatus(): int {
        $resource = $this->resource->resource;
        return
            $resource is Model<_, _, _, _, _> && $resource->wasRecentlyCreated
                ? 201
                : 200;
    }

    // PHP's array_merge_recursive for two arrays: integer keys are
    // appended, and a string key in both becomes the merge of the two
    // values, each wrapped in a list unless it is already an array.
    protected static function mergeRecursive(
        KeyedContainer<arraykey, mixed> $first,
        KeyedContainer<arraykey, mixed> $second,
    ): dict<arraykey, mixed> {
        $merged = dict[];
        $next = 0;
        foreach (vec[$first, $second] as $part) {
            foreach ($part as $key => $value) {
                if ($key is int) {
                    $merged[$next] = $value;
                    $next++;
                } else if (C\contains_key($merged, $key)) {
                    $existing = $merged[$key];
                    $merged[$key] = self::mergeRecursive(
                        $existing is KeyedContainer<_, _>
                            ? $existing
                            : vec[$existing],
                        $value is KeyedContainer<_, _> ? $value : vec[$value],
                    );
                } else {
                    $merged[$key] = $value;
                }
            }
        }
        return $merged;
    }
}
