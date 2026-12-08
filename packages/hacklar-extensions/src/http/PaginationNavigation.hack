namespace Hacklar;

interface PaginationNavigation {
    public function hasPages(): bool;
    public function previousPageUrl(): ?string;
    public function nextPageUrl(): ?string;
    public function path(): string;
    public function perPage(): int;
}
