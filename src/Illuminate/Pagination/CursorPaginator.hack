namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Vec};
use type Facebook\XHP\Core\node;
use type Hacklar\{PaginationLinks, PaginationView};

type CursorPaginatorArray<T> = shape(
    'data' => vec<T>,
    'path' => string,
    'per_page' => int,
    'next_cursor' => ?string,
    'next_page_url' => ?string,
    'prev_cursor' => ?string,
    'prev_page_url' => ?string,
);

final class CursorPaginator<TItem> extends AbstractCursorPaginator<TItem> {
    public function __construct(
        vec<TItem> $items,
        int $perPage,
        ?Cursor $cursor = null,
        CursorPaginatorOptions<TItem> $options = shape(),
    ) {
        invariant($perPage > 0, 'Page size must be positive');
        $hasMore = C\count($items) > $perPage;
        $page = Vec\take($items, $perPage);
        if ($cursor?->pointsToPreviousItems() ?? false)
            $page = Vec\reverse($page);
        parent::__construct($page, $perPage, $cursor, $hasMore, $options);
    }

    public function links(
        ?PaginationView $view = null,
        dict<string, mixed> $data = dict[],
    ): node {
        return $this->render($view, $data);
    }

    public function render(
        ?PaginationView $view = null,
        dict<string, mixed> $data = dict[],
    ): node {
        return PaginationLinks::renderSimple($this, $view, $data);
    }

    public function toArray<TValue>(
        (function(TItem): TValue) $project,
    ): CursorPaginatorArray<TValue> {
        $items = Vec\map($this->items(), $project);
        $next = $this->nextCursor();
        $previous = $this->previousCursor();
        return shape(
            'data' => $items,
            'path' => $this->path(),
            'per_page' => $this->perPage(),
            'next_cursor' => $next?->encode(),
            'next_page_url' => $next is null ? null : $this->url($next),
            'prev_cursor' => $previous?->encode(),
            'prev_page_url' => $previous is null ? null : $this->url($previous),
        );
    }

    public function toJson<TValue>(
        (function(TItem): TValue) $project,
        int $options = 0,
    ): string {
        return \Hacklar\Pagination::encode($this->toArray($project), $options);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers can combine JSON options with pretty formatting. */
    public function toPrettyJson<TValue>(
        (function(TItem): TValue) $project,
        int $options = 0,
    ): string {
        return $this->toJson($project, $options | \JSON_PRETTY_PRINT);
    }
}
