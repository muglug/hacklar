namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Vec};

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
}
