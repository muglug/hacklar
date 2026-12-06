namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Vec};

final class Paginator<TItem> extends AbstractPaginator<TItem> {
    private bool $hasMore;

    public function __construct(
        vec<TItem> $items,
        int $perPage,
        ?int $currentPage = null,
        PaginatorOptions $options = shape(),
    ) {
        invariant($perPage > 0, 'Page size must be positive');
        $this->hasMore = C\count($items) > $perPage;
        parent::__construct(
            Vec\take($items, $perPage),
            $perPage,
            $currentPage,
            $options,
        );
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
}
