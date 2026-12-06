namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Math};
use type Facebook\XHP\Core\node;
use type Lara\PaginationLinks;

type PaginationLink = shape(
    'url' => ?string,
    'label' => string,
    ?'page' => ?int,
    'active' => bool,
);

case type PaginationElement = dict<int, string> | string;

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

    public function links(): node {
        return $this->render();
    }

    public function render(): node {
        return PaginationLinks::render($this);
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
}
