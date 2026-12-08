namespace Illuminate\Contracts\Pagination;

// Laravel's contract for a paginator that knows its total.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's paginator contract. */
interface LengthAwarePaginator<+TItem> extends Paginator<TItem> {
    // Create a range of pagination URLs.
    public function getUrlRange(int $start, int $end): dict<int, string>;

    // Determine the total number of items in the data store.
    public function total(): int;

    // Get the page number of the last available page.
    public function lastPage(): int;
}
