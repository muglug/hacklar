namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Str};
use type Hacklar\PaginationNavigation;

type CursorPaginatorOptions<TItem> = shape(
    ?'path' => string,
    ?'query' => dict<arraykey, mixed>,
    ?'fragment' => string,
    ?'cursorName' => string,
    ?'parameters' => vec<string>,
    ?'parameterResolver' => (function(TItem): \HackCompat\RawRow),
);

abstract class AbstractCursorPaginator<TItem>
    implements \IteratorAggregate<TItem>, \Countable, PaginationNavigation {
    private static ?(function(string): ?Cursor) $currentCursorResolver = null;
    private string $path;
    private dict<arraykey, mixed> $query;
    private ?string $fragment;
    private string $cursorName;
    private vec<string> $parameters;
    private ?(function(TItem): \HackCompat\RawRow) $parameterResolver;

    protected function __construct(
        private vec<TItem> $items,
        private int $perPage,
        private ?Cursor $cursor,
        private bool $hasMore,
        CursorPaginatorOptions<TItem> $options,
    ) {
        $path = $options['path'] ?? '/';
        $this->path = $path === '/' ? $path : Str\trim_right($path, '/');
        $this->query = $options['query'] ?? dict[];
        $this->fragment = $options['fragment'] ?? null;
        $this->cursorName = $options['cursorName'] ?? 'cursor';
        $this->parameters = $options['parameters'] ?? vec[];
        $this->parameterResolver = $options['parameterResolver'] ?? null;
    }

    public static function resolveCurrentCursor(
        string $cursorName = 'cursor',
        ?Cursor $default = null,
    ): ?Cursor {
        $resolver = self::$currentCursorResolver;
        if ($resolver is nonnull) return $resolver($cursorName);

        $request = PaginationState::request();
        if ($request is null) return $default;
        $value = $request->inputValue($cursorName);
        return $value is string ? Cursor::fromEncoded($value) : null;
    }

    public static function currentCursorResolver(
        ?(function(string): ?Cursor) $resolver,
    ): void {
        self::$currentCursorResolver = $resolver;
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
        $resolver = $this->parameterResolver;
        invariant(
            $resolver is nonnull,
            'A cursor paginator needs an item parameter resolver',
        );
        $attributes = $resolver($item);
        $values = dict[];
        foreach ($this->parameters as $parameter) {
            $value = \Hacklar\Value::scalar($attributes[$parameter] ?? null);
            invariant($value is nonnull, 'Cursor columns must be non-null');
            $values[$parameter] = $value;
        }
        return $values;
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
        return
            \Hacklar\Pagination::buildUrl($this->path, $query, $this->fragment);
    }

    public function previousPageUrl(): ?string {
        $cursor = $this->previousCursor();
        return $cursor is null ? null : $this->url($cursor);
    }

    public function nextPageUrl(): ?string {
        $cursor = $this->nextCursor();
        return $cursor is null ? null : $this->url($cursor);
    }

    public function appends(dict<arraykey, mixed> $query): this {
        foreach ($query as $name => $value) {
            if ($name !== $this->cursorName) $this->query[$name] = $value;
        }
        return $this;
    }

    public function withQueryString(): this {
        return $this->appends(Paginator::resolveQueryString(dict[]) ?? dict[]);
    }

    public function withPath(string $path): this {
        $this->path = $path;
        return $this;
    }
}
