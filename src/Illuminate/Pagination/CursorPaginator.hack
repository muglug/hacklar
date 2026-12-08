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

final class CursorPaginator<TItem>
    extends AbstractCursorPaginator<TItem>
    implements \JsonSerializable {
    public function __construct(
        vec<TItem> $items,
        int $perPage,
        ?Cursor $cursor = null,
        CursorPaginatorOptions<TItem> $options = shape(),
    ) {
        parent::__construct(vec[], $perPage, $cursor, false, $options);
        $this->setItems($items);
    }

    // Set the items for the paginator: one page, in the cursor's order.
    protected function setItems(vec<TItem> $items): void {
        $this->hasMore = C\count($items) > $this->perPage();
        $page = Vec\take($items, $this->perPage());
        if ($this->cursor()?->pointsToPreviousItems() ?? false)
            $page = Vec\reverse($page);
        $this->setCollection(new \Illuminate\Support\Collection(dict($page)));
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

    // The paginator's array form, which json_encode() serializes.
    public function jsonSerialize(): CursorPaginatorArray<mixed> {
        return $this->toArray();
    }

    public function toJson(int $options = 0): string {
        return \json_encode($this->toArray(), $options) as string;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers can combine JSON options with pretty formatting. */
    public function toPrettyJson(int $options = 0): string {
        return $this->toJson($options | \JSON_PRETTY_PRINT);
    }
}
