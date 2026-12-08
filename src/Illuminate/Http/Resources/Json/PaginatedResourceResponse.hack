namespace Illuminate\Http\Resources\Json;

use namespace HH\Lib\Dict;
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Pagination\{
    CursorPaginator,
    LengthAwarePaginator,
    Paginator,
};

/**
 * Laravel's paginated resource response. The paginator's array form gives
 * the links and meta; the original content is the collection of the
 * resources' underlying values. The collection always has
 * paginationInformation(), which returns the defaults unless overridden.
 */
final class PaginatedResourceResponse extends ResourceResponse {
    public function __construct(private ResourceCollection $collection) {
        parent::__construct($collection);
    }

    // Create an HTTP response that represents the object.
    <<__Override>>
    public function toResponse(Request $request): JsonResponse {
        $response = new JsonResponse(
            $this->wrap(
                $this->collection->resolve($request),
                self::mergeRecursive(
                    self::mergeRecursive(
                        $this->paginationInformation($request),
                        $this->collection->with($request),
                    ),
                    $this->collection->additional,
                ),
            ),
            $this->calculateStatus(),
            dict[],
            $this->collection->jsonOptions(),
        );
        $response->original = $this->collection->collection?->map(
            ($item, $_) ==> {
                if ($item is JsonResource) return $item->resource;
                if ($item is KeyedContainer<_, _>)
                    return $item['resource'] ?? null;
                return null;
            },
        );
        $this->collection->withResponse($request, $response);
        return $response;
    }

    // Add the pagination information to the response.
    protected function paginationInformation(
        Request $request,
    ): dict<arraykey, mixed> {
        $paginated = $this->paginated();
        $default = dict[
            'links' => $this->paginationLinks($paginated),
            'meta' => $this->meta($paginated),
        ];
        return dict(
            $this->collection
                ->paginationInformation($request, $paginated, $default),
        );
    }

    // The paginator's array form.
    private function paginated(): dict<string, mixed> {
        $paginator = $this->collection->resource;
        if ($paginator is LengthAwarePaginator<_>)
            return Shapes::toDict($paginator->toArray());
        if ($paginator is Paginator<_>)
            return Shapes::toDict($paginator->toArray());
        invariant(
            $paginator is CursorPaginator<_>,
            'Paginated responses need a paginator',
        );
        return Shapes::toDict($paginator->toArray());
    }

    // Get the pagination links for the response.
    protected function paginationLinks(
        dict<string, mixed> $paginated,
    ): dict<string, mixed> {
        return dict[
            'first' => $paginated['first_page_url'] ?? null,
            'last' => $paginated['last_page_url'] ?? null,
            'prev' => $paginated['prev_page_url'] ?? null,
            'next' => $paginated['next_page_url'] ?? null,
        ];
    }

    // Gather the metadata for the response.
    protected function meta(
        dict<string, mixed> $paginated,
    ): dict<string, mixed> {
        return Dict\filter_keys(
            $paginated,
            $key ==> !\HH\Lib\C\contains(
                vec[
                    'data',
                    'first_page_url',
                    'last_page_url',
                    'prev_page_url',
                    'next_page_url',
                ],
                $key,
            ),
        );
    }
}
