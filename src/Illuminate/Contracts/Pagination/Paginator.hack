namespace Illuminate\Contracts\Pagination;

use type Hacklar\PaginationView;

/**
 * Laravel's paginator contract over items of type TItem. appends() takes
 * the query as a dict (addQuery() adds one key), and render() returns the
 * XHP links view.
 */
interface Paginator<+TItem> {
    // Get the URL for a given page.
    public function url(int $page): string;

    // Add a set of query string values to the paginator.
    public function appends(dict<arraykey, mixed> $key): this;

    // Set the URL fragment to be appended to URLs.
    public function fragment(?string $fragment = null): this;

    // Add all current query string values to the paginator.
    public function withQueryString(): this;

    // The URL for the next page, or null.
    public function nextPageUrl(): ?string;

    // Get the URL for the previous page, or null.
    public function previousPageUrl(): ?string;

    // Get all of the items being paginated.
    public function items(): vec<TItem>;

    // Get the "index" of the first item being paginated.
    public function firstItem(): ?int;

    // Get the "index" of the last item being paginated.
    public function lastItem(): ?int;

    // Determine how many items are being shown per page.
    public function perPage(): int;

    // Determine the current page being paginated.
    public function currentPage(): int;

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
