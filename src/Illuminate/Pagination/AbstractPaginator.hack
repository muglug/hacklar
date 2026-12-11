namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{PaginationLinks, PaginationNavigation, PaginationView};

type PaginatorOptions = shape(
    ?'path' => string,
    ?'query' => dict<arraykey, mixed>,
    ?'fragment' => string,
    ?'pageName' => string,
    ?'onEachSide' => int,
);

abstract class AbstractPaginator<TItem>
    implements
        \IteratorAggregate<TItem>,
        \Countable,
        PaginationNavigation,
        \Illuminate\Contracts\Pagination\Paginator<TItem> {
    use \Illuminate\Support\Traits\TransformsToResourceCollection;

    private static ?(function(): string) $currentPathResolver = null;
    private static ?(function(string): int) $currentPageResolver = null;
    private static ?(function(): ?dict<arraykey, mixed>) $queryStringResolver =
        null;
    private static ?(function(): \Illuminate\Contracts\View\Factory)
        $viewFactoryResolver = null;

    public int $onEachSide = 3;

    private string $path;
    private dict<arraykey, mixed> $query;
    private ?string $fragment;
    private string $pageName;
    private int $currentPage;
    // The options given to the constructor, which getOptions returns.
    private PaginatorOptions $options;

    protected function __construct(
        private vec<TItem> $items,
        private int $perPage,
        ?int $currentPage,
        PaginatorOptions $options,
    ) {
        invariant($perPage >= 0, 'Page size must not be negative');
        $path = $options['path'] ?? '/';
        $this->path = $path === '/' ? $path : Str\trim_right($path, '/');
        $this->query = $options['query'] ?? dict[];
        $this->fragment = $options['fragment'] ?? null;
        $this->pageName = $options['pageName'] ?? 'page';
        $this->onEachSide = $options['onEachSide'] ?? $this->onEachSide;
        $this->options = $options;
        $this->currentPage = 1;
        $this->currentPage =
            $this->setCurrentPage($currentPage, $this->pageName);
    }

    /**
     * Get the current page for the request: the given page, else the
     * resolved one, or 1 when it is not a valid page number. Laravel
     * defines this on Paginator (without the page name) and on
     * LengthAwarePaginator; both share it here.
     */
    protected function setCurrentPage(
        ?int $currentPage,
        string $pageName,
    ): int {
        if ($currentPage is null || $currentPage === 0)
            $currentPage = self::resolveCurrentPage($pageName);
        return $this->isValidPageNumber($currentPage) ? $currentPage : 1;
    }

    /**
     * Get an instance of the view factory from the resolver. Pagination
     * links render as XHP through PaginationView, so the factory is only
     * kept for callers that ask for it, as Laravel's service provider sets
     * the resolver.
     */
    public static function viewFactory(): \Illuminate\Contracts\View\Factory {
        $resolver = self::$viewFactoryResolver;
        if ($resolver is null)
            throw new \LogicException('No pagination view factory resolver.');
        return $resolver();
    }

    // Set the view factory resolver callback.
    public static function viewFactoryResolver(
        (function(): \Illuminate\Contracts\View\Factory) $resolver,
    ): void {
        self::$viewFactoryResolver = $resolver;
    }

    public static function defaultView(?PaginationView $view): void {
        PaginationLinks::defaultView($view);
    }

    public static function defaultSimpleView(?PaginationView $view): void {
        PaginationLinks::defaultSimpleView($view);
    }

    // Laravel's useTailwind(): Tailwind is Laravel's default view, so this
    // restores the built-in views (plain, accessible markup here rather
    // than Tailwind's classes).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function useTailwind(): void {
        self::defaultView(null);
        self::defaultSimpleView(null);
    }

    // Use Bootstrap styling (Bootstrap 4) for the generated links.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function useBootstrap(): void {
        self::useBootstrapFour();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function useBootstrapThree(): void {
        self::defaultView(\Hacklar\BootstrapPagination::view(false));
        self::defaultSimpleView(
            \Hacklar\BootstrapPagination::simpleView(false),
        );
    }

    public static function useBootstrapFour(): void {
        self::defaultView(\Hacklar\BootstrapPagination::view(true));
        self::defaultSimpleView(\Hacklar\BootstrapPagination::simpleView(true));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function useBootstrapFive(): void {
        self::useBootstrapFour();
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
        $page = \filter_var($request->input($pageName), \FILTER_VALIDATE_INT);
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

    // Laravel's loadMorph on the page's models: see Eloquent Collection's
    // loadMorph(), which takes one morph type's target per call. The items
    // must be models.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorph<
        TRelations,
        TValue,
        TRelated as \HackCompat\Database\HasRelations<TRelatedRelations>,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TItem, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\EagerLoad<TRelated>>
            ...$relations
    ): Awaitable<this>
    where
        TItem as \HackCompat\Database\EloquentModel,
        TItem as \HackCompat\Database\HasRelations<TRelations> {
        await (new \Illuminate\Database\Eloquent\Collection($this->items()))
            ->loadMorph($relation, $target, ...$relations);
        return $this;
    }

    // Laravel's loadMorphCount on the page's models.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphCount<
        TRelations,
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as \Illuminate\Database\Eloquent\Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TItem, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<
            TRelatedRelations,
            \Hacklar\AggregateRelation<TRelated>,
        > ...$relations
    ): Awaitable<this>
    where
        TItem as \HackCompat\Database\EloquentModel,
        TItem as \HackCompat\Database\HasRelations<TRelations> {
        // As Collection::loadMorphCount(), which Hakana cannot be passed
        // this method's self-referencing TRelated bound.
        $items = $this->items();
        $first = C\first($items);
        if ($first is null) return $this;
        foreach (
            await $first::relation($relation)
                ->morphTargets($first->getConnection(), $items, $target) as
                $model
        )
            await $model->loadAggregate(
                ...Vec\map(
                    $relations,
                    $label ==> $model::relation($label)
                        ->count(),
                )
            );
        return $this;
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
            : ($this->currentPage() - 1) * $this->perPage() + 1;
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
        return $this->path.
            (Str\contains($this->path, '?') ? '&' : '?').
            \Illuminate\Support\Arr::query($query).
            $this->buildFragment();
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

    public function appends(dict<arraykey, mixed> $key): this {
        return $this->appendArray($key);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function addQuery(arraykey $key, mixed $value): this {
        if ($key !== $this->pageName) $this->query[$key] = $value;
        return $this;
    }

    public function fragment(?string $fragment = null): this {
        $this->fragment = $fragment;
        return $this;
    }

    public function getFragment(): ?string {
        return $this->fragment;
    }

    public function getOptions(): PaginatorOptions {
        return $this->options;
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

    public function offsetExists(int $key): bool {
        return C\contains_key($this->items, $key);
    }

    public function offsetGet(int $key): ?TItem {
        return $this->items[$key] ?? null;
    }

    // A null key appends; otherwise the key must name an item or the next
    // index, as items are a list.
    public function offsetSet(?int $key, TItem $value): void {
        if ($key is null || $key === C\count($this->items)) {
            $this->items[] = $value;
            return;
        }
        invariant(
            C\contains_key($this->items, $key),
            'Paginator items are a list',
        );
        $this->items[$key] = $value;
    }

    // Removes the item; later items move down, as items are a list.
    public function offsetUnset(int $key): void {
        $this->items = Vec\concat(
            Vec\take($this->items, $key),
            Vec\drop($this->items, $key + 1),
        );
    }

    public function tap((function(this): mixed) $callback): this {
        $callback($this);
        return $this;
    }

    abstract public function render(
        ?PaginationView $view = null,
        dict<string, mixed> $data = dict[],
    ): \Facebook\XHP\Core\node;

    public async function toHtml(): Awaitable<string> {
        return await $this->render()->toStringAsync();
    }

    // Whether __toString() escapes the rendered HTML.
    private bool $escapeWhenCastingToString = false;

    // Render the paginator's links. XHP renders asynchronously, so this
    // joins toHtml().
    public function __toString(): string {
        $html = \HH\Asio\join($this->toHtml());
        return $this->escapeWhenCastingToString
            ? \htmlspecialchars($html, \ENT_QUOTES, 'UTF-8')
            : $html;
    }

    // Escape the string representation when __toString() is called.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function escapeWhenCastingToString(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $escape = true,
    ): this {
        $this->escapeWhenCastingToString = $escape;
        return $this;
    }

    protected function appendArray(dict<arraykey, mixed> $keys): this {
        foreach ($keys as $key => $value)
            $this->addQuery($key, $value);
        return $this;
    }

    protected function buildFragment(): string {
        return $this->fragment is null || $this->fragment === ''
            ? ''
            : '#'.$this->fragment;
    }
}
