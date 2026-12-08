namespace Illuminate\Contracts\Pagination;

use type Hacklar\PaginationView;
use type Illuminate\Pagination\Cursor;

/**
 * Laravel's cursor paginator contract over items of type TItem. appends()
 * takes the query as a dict, and render() returns the XHP links view.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's paginator contract. */
interface CursorPaginator<+TItem> {
    // Get the URL for a given cursor.
    public function url(?Cursor $cursor): string;

    // Add a set of query string values to the paginator.
    public function appends(dict<arraykey, mixed> $key): this;

    // Set the URL fragment to be appended to URLs.
    public function fragment(?string $fragment = null): this;

    // Add all current query string values to the paginator.
    public function withQueryString(): this;

    // Get the URL for the previous page, or null.
    public function previousPageUrl(): ?string;

    // The URL for the next page, or null.
    public function nextPageUrl(): ?string;

    // Get all of the items being paginated.
    public function items(): vec<TItem>;

    // Get the "cursor" of the previous set of items.
    public function previousCursor(): ?Cursor;

    // Get the "cursor" of the next set of items.
    public function nextCursor(): ?Cursor;

    // Determine how many items are being shown per page.
    public function perPage(): int;

    // Get the current cursor being paginated.
    public function cursor(): ?Cursor;

    // Determine if there are enough items to split into multiple pages.
    public function hasPages(): bool;

    // Determine if there are more items in the data store.
    public function hasMorePages(): bool;

    // Get the base path for paginator generated URLs.
    public function path(): string;

    // Determine if the list of items is empty or not.
    public function isEmpty(): bool;

    // Determine if the list of items is not empty.
    public function isNotEmpty(): bool;

    // Render the paginator using a given view.
    public function render(
        ?PaginationView $view = null,
        dict<string, mixed> $data = dict[],
    ): \Facebook\XHP\Core\node;
}
