namespace Illuminate\Pagination;

use namespace HH\Lib\Math;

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
