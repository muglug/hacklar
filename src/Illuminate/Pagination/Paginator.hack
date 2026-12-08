namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Vec};
use type Facebook\XHP\Core\node;
use type Hacklar\{PaginationLinks, PaginationView};

type PaginatorArray<T> = shape(
    'current_page' => int,
    'current_page_url' => string,
    'data' => vec<T>,
    'first_page_url' => string,
    'from' => ?int,
    'next_page_url' => ?string,
    'path' => string,
    'per_page' => int,
    'prev_page_url' => ?string,
    'to' => ?int,
);

final class Paginator<TItem>
    extends AbstractPaginator<TItem>
    implements \JsonSerializable {
    private bool $hasMore;

    public function __construct(
        vec<TItem> $items,
        int $perPage,
        ?int $currentPage = null,
        PaginatorOptions $options = shape(),
    ) {
        $this->hasMore = false;
        parent::__construct(vec[], $perPage, $currentPage, $options);
        $this->setItems($items);
    }

    // Set the items for the paginator: one page, noting whether more
    // follow.
    protected function setItems(vec<TItem> $items): void {
        $this->hasMore = C\count($items) > $this->perPage();
        $this->setCollection(new \Illuminate\Support\Collection(
            dict(Vec\take($items, $this->perPage())),
        ));
    }

    public function hasMorePagesWhen(bool $hasMore = true): this {
        $this->hasMore = $hasMore;
        return $this;
    }

    public function hasMorePages(): bool {
        return $this->hasMore;
    }

    public function nextPageUrl(): ?string {
        return
            $this->hasMorePages() ? $this->url($this->currentPage() + 1) : null;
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
    public function toArray(): PaginatorArray<mixed> {
        return shape(
            'current_page' => $this->currentPage(),
            'current_page_url' => $this->url($this->currentPage()),
            'data' => Vec\map(
                $this->items(),
                $item ==> $item is \Illuminate\Contracts\Support\Arrayable<_, _>
                    ? $item->toArray()
                    : $item,
            ),
            'first_page_url' => $this->url(1),
            'from' => $this->firstItem(),
            'next_page_url' => $this->nextPageUrl(),
            'path' => $this->path(),
            'per_page' => $this->perPage(),
            'prev_page_url' => $this->previousPageUrl(),
            'to' => $this->lastItem(),
        );
    }

    // The paginator's array form, which json_encode() serializes.
    public function jsonSerialize(): PaginatorArray<mixed> {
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
