namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Math, Vec};
use type Facebook\XHP\Core\node;
use type Hacklar\{PaginationLinks, PaginationView};

type PaginationLink = shape(
    'url' => ?string,
    'label' => string,
    ?'page' => ?int,
    'active' => bool,
);

case type PaginationElement = dict<int, string> | string;

type LengthAwarePaginatorArray<T> = shape(
    'current_page' => int,
    'data' => vec<T>,
    'first_page_url' => string,
    'from' => ?int,
    'last_page' => int,
    'last_page_url' => string,
    'links' => vec<PaginationLink>,
    'next_page_url' => ?string,
    'path' => string,
    'per_page' => int,
    'prev_page_url' => ?string,
    'to' => ?int,
    'total' => int,
);

final class LengthAwarePaginator<TItem> extends AbstractPaginator<TItem> {
    private int $lastPage;

    public function __construct(
        vec<TItem> $items,
        private int $total,
        int $perPage,
        ?int $currentPage = null,
        PaginatorOptions $options = shape(),
    ) {
        parent::__construct($items, $perPage, $currentPage, $options);
        $this->lastPage =
            $total < 1 ? 1 : Math\int_div($total - 1, $perPage) + 1;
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
        return PaginationLinks::render($this, $view, $data);
    }

    public function linkCollection(): vec<PaginationLink> {
        $current = $this->currentPage();
        $links = vec[shape(
            'url' => $this->previousPageUrl(),
            'label' => 'Previous',
            'page' => $this->onFirstPage() ? null : $current - 1,
            'active' => false,
        )];
        foreach ($this->elements() as $element) {
            if ($element is string) {
                $links[] = shape(
                    'url' => null,
                    'label' => $element,
                    'active' => false,
                );
            } else {
                foreach ($element as $page => $url) {
                    $links[] = shape(
                        'url' => $url,
                        'label' => (string)$page,
                        'page' => $page,
                        'active' => $page === $current,
                    );
                }
            }
        }
        $links[] = shape(
            'url' => $this->nextPageUrl(),
            'label' => 'Next',
            'page' => $this->hasMorePages() ? $current + 1 : null,
            'active' => false,
        );
        return $links;
    }

    protected function elements(): vec<PaginationElement> {
        $window = UrlWindow::make($this);
        $elements = vec[];
        foreach (
            vec[$window['first'], $window['slider'], $window['last']] as $range
        ) {
            if ($range is null) continue;
            if (!C\is_empty($elements)) $elements[] = '...';
            $elements[] = $range;
        }
        return $elements;
    }

    public function total(): int {
        return $this->total;
    }
    public function lastPage(): int {
        return $this->lastPage;
    }

    public function hasMorePages(): bool {
        return $this->currentPage() < $this->lastPage();
    }

    public function nextPageUrl(): ?string {
        return
            $this->hasMorePages() ? $this->url($this->currentPage() + 1) : null;
    }

    public function toArray<TValue>(
        (function(TItem): TValue) $project,
    ): LengthAwarePaginatorArray<TValue> {
        return shape(
            'current_page' => $this->currentPage(),
            'data' => Vec\map($this->items(), $project),
            'first_page_url' => $this->url(1),
            'from' => $this->firstItem(),
            'last_page' => $this->lastPage(),
            'last_page_url' => $this->url($this->lastPage()),
            'links' => $this->linkCollection(),
            'next_page_url' => $this->nextPageUrl(),
            'path' => $this->path(),
            'per_page' => $this->perPage(),
            'prev_page_url' => $this->previousPageUrl(),
            'to' => $this->lastItem(),
            'total' => $this->total(),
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
