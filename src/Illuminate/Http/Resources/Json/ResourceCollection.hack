namespace Illuminate\Http\Resources\Json;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Pagination\{AbstractCursorPaginator, AbstractPaginator};
use type Illuminate\Support\Collection;

/**
 * Laravel's resource collection. It takes an array, a collection or a
 * paginator; $collection holds the collected resources, keyed as the
 * input was. A paginator stays the resource, and the paginated response
 * reads its links and meta from it. paginationInformation() is declared
 * here and returns the default links and meta, since Laravel's
 * method_exists() check has no Hack counterpart; override it to change
 * them.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend resource collections. */
class ResourceCollection
    extends JsonResource
    implements \Countable, \IteratorAggregate<mixed> {
    use \Illuminate\Http\Resources\CollectsResources;

    const type TResource = mixed;

    // The resource that this resource collects.
    public ?class<JsonResource> $collects = null;

    // The mapped collection instance.
    public ?Collection<arraykey, mixed> $collection = null;

    // Indicates if all existing request query parameters should be added
    // to pagination links.
    protected bool $preserveAllQueryParameters = false;

    // The query parameters that should be added to the pagination links.
    protected ?dict<arraykey, mixed> $queryParameters = null;

    public function __construct(mixed $resource) {
        parent::__construct($resource);
        $this->resource = $this->collectResource($resource);
    }

    // Indicate that all current query parameters should be appended to
    // pagination links.
    public function preserveQuery(): this {
        $this->preserveAllQueryParameters = true;
        return $this;
    }

    // Specify the query string parameters that should be present on
    // pagination links.
    public function withQuery(dict<arraykey, mixed> $query): this {
        $this->preserveAllQueryParameters = false;
        $this->queryParameters = $query;
        return $this;
    }

    // Return the count of items in the resource collection.
    public function count(): int {
        return $this->collection?->count() ?? 0;
    }

    // Transform the resource into a JSON array: each resource resolved, or
    // each item's array form. Keys 0 to n-1 give a vec, as a PHP list.
    <<__Override>>
    public function toArray(Request $request): mixed {
        $items = Dict\map(
            $this->collection?->all() ?? dict[],
            $item ==> {
                if ($item is JsonResource) return $item->resolve($request);
                if ($item is \Illuminate\Contracts\Support\Arrayable<_, _>)
                    return $item->toArray();
                if ($item is \JsonSerializable) return $item->jsonSerialize();
                return $item;
            },
        );
        return Vec\keys($items) === Vec\range(0, C\count($items) - 1)
            ? vec($items)
            : $items;
    }

    // Create an HTTP response that represents the object.
    <<__Override>>
    public function toResponse(Request $request): JsonResponse {
        $resource = $this->resource;
        if (
            $resource is AbstractPaginator<_> ||
            $resource is AbstractCursorPaginator<_>
        )
            return $this->preparePaginatedResponse($request);
        return parent::toResponse($request);
    }

    // Create a paginate-aware HTTP response.
    protected function preparePaginatedResponse(
        Request $request,
    ): JsonResponse {
        $query = $this->preserveAllQueryParameters
            ? $request->query
            : $this->queryParameters;
        $resource = $this->resource;
        if ($query is nonnull) {
            if ($resource is AbstractPaginator<_>) {
                $resource->appends($query);
            } else if ($resource is AbstractCursorPaginator<_>) {
                $resource->appends($query);
            }
        }
        return (new PaginatedResourceResponse($this))->toResponse($request);
    }

    // The pagination information of a paginated response: by default the
    // links and meta Laravel builds.
    public function paginationInformation(
        Request $_request,
        dict<string, mixed> $_paginated,
        dict<string, mixed> $default,
    ): dict<string, mixed> {
        return $default;
    }
}
