namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{PaginationNavigation, PaginationView};

type CursorPaginatorOptions<TItem> = shape(
    ?'path' => string,
    ?'query' => dict<arraykey, mixed>,
    ?'fragment' => string,
    ?'cursorName' => string,
    ?'parameters' => vec<string>,
    ?'parameterResolver' => (function(TItem): \HackCompat\RawRow),
);

abstract class AbstractCursorPaginator<TItem>
    implements
        \IteratorAggregate<TItem>,
        \Countable,
        PaginationNavigation,
        \Illuminate\Contracts\Pagination\CursorPaginator<TItem> {
    use \Illuminate\Support\Traits\TransformsToResourceCollection;

    private static ?(function(string): ?Cursor) $currentCursorResolver = null;
    private string $path;
    private dict<arraykey, mixed> $query;
    private ?string $fragment;
    private string $cursorName;
    private vec<string> $parameters;
    private ?(function(TItem): \HackCompat\RawRow) $parameterResolver;
    // The options given to the constructor, which getOptions returns.
    private CursorPaginatorOptions<TItem> $options;

    protected function __construct(
        private vec<TItem> $items,
        private int $perPage,
        private ?Cursor $cursor,
        protected bool $hasMore,
        CursorPaginatorOptions<TItem> $options,
    ) {
        $path = $options['path'] ?? '/';
        $this->path = $path === '/' ? $path : Str\trim_right($path, '/');
        $this->query = $options['query'] ?? dict[];
        $this->fragment = $options['fragment'] ?? null;
        $this->cursorName = $options['cursorName'] ?? 'cursor';
        $this->parameters = $options['parameters'] ?? vec[];
        $this->parameterResolver = $options['parameterResolver'] ?? null;
        $this->options = $options;
    }

    public static function resolveCurrentCursor(
        string $cursorName = 'cursor',
        ?Cursor $default = null,
    ): ?Cursor {
        $resolver = self::$currentCursorResolver;
        if ($resolver is nonnull) return $resolver($cursorName);

        $request = PaginationState::request();
        if ($request is null) return $default;
        $value = $request->input($cursorName);
        return $value is string ? Cursor::fromEncoded($value) : null;
    }

    public static function currentCursorResolver(
        ?(function(string): ?Cursor) $resolver,
    ): void {
        self::$currentCursorResolver = $resolver;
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

    public function path(): string {
        return $this->path;
    }
    public function perPage(): int {
        return $this->perPage;
    }
    public function cursor(): ?Cursor {
        return $this->cursor;
    }
    public function getCursorName(): string {
        return $this->cursorName;
    }

    public function onFirstPage(): bool {
        return $this->cursor is null ||
            ($this->cursor->pointsToPreviousItems() && !$this->hasMore);
    }

    public function hasMorePages(): bool {
        return $this->hasMore ||
            ($this->cursor?->pointsToPreviousItems() ?? false);
    }

    public function hasPages(): bool {
        return !$this->onFirstPage() || $this->hasMorePages();
    }
    public function onLastPage(): bool {
        return !$this->hasMorePages();
    }

    public function getParametersForItem(
        TItem $item,
    ): dict<string, \HackCompat\Scalar> {
        if (C\is_empty($this->parameters)) return dict[];
        // Laravel reads array items by key; a resolver covers other items.
        $resolver = $this->parameterResolver;
        if ($resolver is nonnull) {
            $attributes = $resolver($item);
        } else if ($item is KeyedContainer<_, _>) {
            $attributes = dict($item);
        } else {
            invariant_violation(
                'A cursor paginator needs an item parameter resolver',
            );
        }
        $values = dict[];
        foreach ($this->parameters as $parameter) {
            $value = \Hacklar\Value::scalar(
                $this->ensureParameterIsPrimitive(
                    $attributes[$parameter] ?? null,
                ),
            );
            invariant($value is nonnull, 'Cursor columns must be non-null');
            $values[$parameter] = $value;
        }
        return $values;
    }

    // Ensure the parameter is a primitive type: a Stringable object is
    // cast to its string.
    protected function ensureParameterIsPrimitive(mixed $parameter): mixed {
        return $parameter is \StringishObject
            ? $parameter->__toString()
            : $parameter;
    }

    public function getCursorForItem(TItem $item, bool $isNext = true): Cursor {
        return new Cursor($this->getParametersForItem($item), $isNext);
    }

    public function previousCursor(): ?Cursor {
        $first = $this->items[0] ?? null;
        return $first is null || $this->onFirstPage()
            ? null
            : $this->getCursorForItem($first, false);
    }

    public function nextCursor(): ?Cursor {
        $last = C\last($this->items);
        return $last is null || !$this->hasMorePages()
            ? null
            : $this->getCursorForItem($last);
    }

    public function url(?Cursor $cursor): string {
        $query = $this->query;
        if ($cursor is nonnull) $query[$this->cursorName] = $cursor->encode();
        return $this->path.
            (Str\contains($this->path, '?') ? '&' : '?').
            \Illuminate\Support\Arr::query($query).
            $this->buildFragment();
    }

    public function previousPageUrl(): ?string {
        $cursor = $this->previousCursor();
        return $cursor is null ? null : $this->url($cursor);
    }

    public function nextPageUrl(): ?string {
        $cursor = $this->nextCursor();
        return $cursor is null ? null : $this->url($cursor);
    }

    public function appends(dict<arraykey, mixed> $key): this {
        return $this->appendArray($key);
    }

    public function withQueryString(): this {
        return $this->appends(Paginator::resolveQueryString(dict[]) ?? dict[]);
    }

    public function withPath(string $path): this {
        $this->path = $path;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function addQuery(arraykey $key, mixed $value): this {
        if ($key !== $this->cursorName) $this->query[$key] = $value;
        return $this;
    }

    public function fragment(?string $fragment = null): this {
        $this->fragment = $fragment;
        return $this;
    }

    public function getOptions(): CursorPaginatorOptions<TItem> {
        return $this->options;
    }

    public function setCursorName(string $name): this {
        $this->cursorName = $name;
        return $this;
    }

    public function setPath(string $path): this {
        return $this->withPath($path);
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

    // Maps the page's items in place, keeping their type.
    public function through((function(TItem): TItem) $callback): this {
        $this->items = Vec\map($this->items, $callback);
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

    // Render the paginator's links. XHP renders asynchronously, so this
    // joins toHtml().
    public function __toString(): string {
        return \HH\Asio\join($this->toHtml());
    }

    // Get an instance of the view factory from the resolver.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function viewFactory(): \Illuminate\Contracts\View\Factory {
        return Paginator::viewFactory();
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
