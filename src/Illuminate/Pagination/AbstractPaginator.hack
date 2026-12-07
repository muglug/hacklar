namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{PaginationLinks, PaginationNavigation, PaginationView};

type PaginatorOptions = shape(
    ?'path' => string,
    ?'query' => dict<arraykey, mixed>,
    ?'fragment' => string,
    ?'pageName' => string,
);

abstract class AbstractPaginator<TItem>
    implements \IteratorAggregate<TItem>, \Countable, PaginationNavigation {
    private static ?(function(): string) $currentPathResolver = null;
    private static ?(function(string): int) $currentPageResolver = null;
    private static ?(function(): ?dict<arraykey, mixed>) $queryStringResolver =
        null;

    public int $onEachSide = 3;

    private string $path;
    private dict<arraykey, mixed> $query;
    private ?string $fragment;
    private string $pageName;
    private int $currentPage;

    protected function __construct(
        private vec<TItem> $items,
        private int $perPage,
        ?int $currentPage,
        PaginatorOptions $options,
    ) {
        invariant($perPage > 0, 'Page size must be positive');
        $path = $options['path'] ?? '/';
        $this->path = $path === '/' ? $path : Str\trim_right($path, '/');
        $this->query = $options['query'] ?? dict[];
        $this->fragment = $options['fragment'] ?? null;
        $this->pageName = $options['pageName'] ?? 'page';
        $this->currentPage = 1;
        if ($currentPage is null || $currentPage === 0) {
            $this->currentPage = self::resolveCurrentPage($this->pageName);
        } else if ($this->isValidPageNumber($currentPage)) {
            $this->currentPage = $currentPage;
        }
    }

    public static function defaultView(?PaginationView $view): void {
        PaginationLinks::defaultView($view);
    }

    public static function defaultSimpleView(?PaginationView $view): void {
        PaginationLinks::defaultSimpleView($view);
    }

    public static function resolveCurrentPage(
        string $pageName = 'page',
        int $default = 1,
    ): int {
        $resolver = self::$currentPageResolver;
        if ($resolver is nonnull) {
            $page = $resolver($pageName);
            return $page > 0 ? $page : 1;
        }

        $request = PaginationState::request();
        if ($request is null) return $default > 0 ? $default : 1;
        $page =
            \filter_var($request->inputValue($pageName), \FILTER_VALIDATE_INT);
        return $page is int && $page > 0 ? $page : 1;
    }

    public static function currentPageResolver(
        ?(function(string): int) $resolver,
    ): void {
        self::$currentPageResolver = $resolver;
    }

    public static function resolveCurrentPath(string $default = '/'): string {
        $resolver = self::$currentPathResolver;
        return $resolver is null
            ? PaginationState::request()?->path ?? $default
            : $resolver();
    }

    public static function currentPathResolver(
        ?(function(): string) $resolver,
    ): void {
        self::$currentPathResolver = $resolver;
    }

    public static function resolveQueryString(
        ?dict<arraykey, mixed> $default = null,
    ): ?dict<arraykey, mixed> {
        $resolver = self::$queryStringResolver;
        return $resolver is null
            ? PaginationState::request()?->query ?? $default
            : $resolver();
    }

    public static function queryStringResolver(
        ?(function(): ?dict<arraykey, mixed>) $resolver,
    ): void {
        self::$queryStringResolver = $resolver;
    }

    public function items(): vec<TItem> {
        return $this->items;
    }
    public function count(): int {
        return C\count($this->items);
    }
    public function isEmpty(): bool {
        return C\is_empty($this->items);
    }
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    public function getIterator(): \HH\Iterator<TItem> {
        return new \ArrayIterator<TItem>($this->items);
    }

    public function perPage(): int {
        return $this->perPage;
    }
    public function currentPage(): int {
        return $this->currentPage;
    }
    public function getPageName(): string {
        return $this->pageName;
    }
    public function path(): string {
        return $this->path;
    }

    public function firstItem(): ?int {
        return $this->isEmpty()
            ? null
            : \Hacklar\Pagination::offset(
                $this->currentPage(),
                $this->perPage(),
            ) +
            1;
    }

    public function lastItem(): ?int {
        $first = $this->firstItem();
        return $first is null ? null : $first + $this->count() - 1;
    }

    public function onFirstPage(): bool {
        return $this->currentPage() === 1;
    }
    public function onLastPage(): bool {
        return !$this->hasMorePages();
    }
    public function hasPages(): bool {
        return !$this->onFirstPage() || $this->hasMorePages();
    }
    abstract public function hasMorePages(): bool;
    abstract public function nextPageUrl(): ?string;

    public function url(int $page): string {
        $query = $this->query;
        $query[$this->pageName] = $page < 1 ? 1 : $page;
        return
            \Hacklar\Pagination::buildUrl($this->path, $query, $this->fragment);
    }

    public function getUrlRange(int $start, int $end): dict<int, string> {
        $urls = dict[];
        $step = $start <= $end ? 1 : -1;
        for ($page = $start; ; $page += $step) {
            $urls[$page] = $this->url($page);
            if ($page === $end) return $urls;
        }
    }

    public function onEachSide(int $count): this {
        $this->onEachSide = $count;
        return $this;
    }

    public function previousPageUrl(): ?string {
        return
            $this->onFirstPage() ? null : $this->url($this->currentPage() - 1);
    }

    public function appends(dict<arraykey, mixed> $query): this {
        foreach ($query as $name => $value)
            $this->addQuery($name, $value);
        return $this;
    }

    public function addQuery(arraykey $key, mixed $value): this {
        if ($key !== $this->pageName) $this->query[$key] = $value;
        return $this;
    }

    public function fragment(?string $fragment): this {
        $this->fragment = $fragment;
        return $this;
    }

    public function getFragment(): ?string {
        return $this->fragment;
    }

    public function getOptions(): PaginatorOptions {
        $options = shape(
            'path' => $this->path,
            'query' => $this->query,
            'pageName' => $this->pageName,
        );
        if ($this->fragment is nonnull) $options['fragment'] = $this->fragment;
        return $options;
    }

    public function setPageName(string $name): this {
        $this->pageName = $name;
        return $this;
    }

    public function setPath(string $path): this {
        return $this->withPath($path);
    }

    protected function isValidPageNumber(int $page): bool {
        return $page >= 1;
    }

    public function getCollection(
    ): \Illuminate\Support\Collection<int, TItem> {
        return new \Illuminate\Support\Collection(dict($this->items));
    }

    public function setCollection(
        \Illuminate\Support\Collection<int, TItem> $collection,
    ): this {
        $this->items = vec($collection->all());
        return $this;
    }

    // Laravel's through maps the page's items in place; Hack keeps the
    // item type, so the callback returns the same type.
    public function through((function(TItem): TItem) $callback): this {
        $this->items = Vec\map($this->items, $callback);
        return $this;
    }

    public function withQueryString(): this {
        return $this->appends(self::resolveQueryString(dict[]) ?? dict[]);
    }

    public function withPath(string $path): this {
        $this->path = $path;
        return $this;
    }
}
