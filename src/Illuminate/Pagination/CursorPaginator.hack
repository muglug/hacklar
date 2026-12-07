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

    // Arrayable items are converted, as Laravel's collection toArray does.
    public function toArray(): CursorPaginatorArray<mixed> {
        $items = Vec\map(
            $this->items(),
            $item ==> $item is \Illuminate\Contracts\Support\Arrayable<_, _>
                ? $item->toArray()
                : $item,
        );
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

    public function toJson(int $options = 0): string {
        return \Hacklar\Pagination::encode($this->toArray(), $options);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers can combine JSON options with pretty formatting. */
    public function toPrettyJson(int $options = 0): string {
        return $this->toJson($options | \JSON_PRETTY_PRINT);
    }
}
