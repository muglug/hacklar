namespace Laravel\Inertia;

use namespace HH\Lib\{C, Str, Vec};
enum PropLoad: string {
    LAZY = 'lazy';
    ALWAYS = 'always';
    OPTIONAL = 'optional';
    DEFERRED = 'deferred';
}
enum PropMerge: string as string {
    APPEND = 'mergeProps';
    PREPEND = 'prependProps';
    DEEP = 'deepMergeProps';
}
type ScrollInfo = shape(
    'pageName' => string,
    'previousPage' => ?arraykey,
    'nextPage' => ?arraykey,
    'currentPage' => ?arraykey,
);
enum LiveChannelType: string as string {
    PUBLIC = 'public';
    PRIVATE = 'private';
    PRESENCE = 'presence';
    ENCRYPTED_PRIVATE = 'encrypted-private';
}

type LiveListener = shape(
    'channel' =>
        shape('type' => \Laravel\Inertia\LiveChannelType, 'name' => string),
    'events' => vec<string>,
);

type LiveProp = shape(
    'listeners' => vec<\Laravel\Inertia\LiveListener>,
    ?'throttle' => int,
);

type PropOptions = shape(
    ?'load' => \Laravel\Inertia\PropLoad,
    ?'group' => string,
    ?'rescue' => bool,
    ?'merge' => \Laravel\Inertia\PropMerge,
    ?'path' => string,
    ?'match' => string,
    ?'once' => string,
    ?'expires_at_ms' => int,
    ?'scroll' => (function(mixed): \Laravel\Inertia\ScrollInfo),
    ?'live' => \Laravel\Inertia\LiveProp,
);

final class InertiaProp {
    public function __construct(
        public (function(): Awaitable<mixed>) $resolve,
        public \Laravel\Inertia\PropOptions $options = shape(),
    ) {}
}

final class InertiaProps {
    private bool $visit;
    private bool $partial;
    private keyset<string> $only;
    private keyset<string> $except;
    private keyset<string> $reset;
    private keyset<string> $loaded;
    private dict<string, vec<string>> $deferred = dict[];
    private vec<string> $rescued = vec[];
    private dict<string, shape('prop' => string, 'expiresAt' => ?int)> $once =
        dict[];
    private dict<\Laravel\Inertia\PropMerge, vec<string>> $merge = dict[];
    private vec<string> $matches = vec[];
    private dict<string, mixed> $scroll = dict[];
    private dict<string, \Laravel\Inertia\LiveProp> $live = dict[];

    private function __construct(
        private \Illuminate\Http\Request $request,
        string $component,
    ) {
        $this->visit = ($request->headers['x-inertia'] ?? '') === 'true';
        $this->partial = $this->visit &&
            ($request->headers['x-inertia-partial-component'] ?? '') ===
                $component;
        $this->only = self::header($request, 'x-inertia-partial-data');
        $this->except = self::header($request, 'x-inertia-partial-except');
        $this->reset = self::header($request, 'x-inertia-reset');
        $this->loaded = self::header($request, 'x-inertia-except-once-props');
    }

    private static function header(
        \Illuminate\Http\Request $r,
        string $name,
    ): keyset<string> {
        $values = keyset[];
        foreach (Str\split($r->headers[$name] ?? '', ',') as $entry) {
            $key = Str\trim($entry);
            if ($key !== '') $values[] = $key;
        }
        return $values;
    }
    public static async function resolve(
        \Illuminate\Http\Request $r,
        string $component,
        dict<string, mixed> $all,
    ): Awaitable<(dict<string, mixed>, dict<string, mixed>)> {
        $resolver = new self($r, $component);
        $expanded = dict[];
        // A dotted page prop may extend a shared map without replacing its siblings.
        foreach ($all as $name => $prop)
            if (!Str\contains($name, '.')) $expanded[$name] = $prop;
        foreach ($all as $name => $prop) {
            $segments = Str\split($name, '.', 2);
            if (C\count($segments) < 2) continue;
            $root = $segments[0];
            $expanded[$root] =
                self::insert($expanded[$root] ?? null, $segments[1], $prop);
        }
        return tuple(
            await $resolver->values($expanded, '', false),
            $resolver->metadata(),
        );
    }

    private static function insert(
        mixed $existing,
        string $path,
        mixed $value,
    ): mixed {
        if ($existing is \Laravel\Inertia\InertiaProp)
            return new \Laravel\Inertia\InertiaProp(
                async () ==>
                    self::insert(await ($existing->resolve)(), $path, $value),
                $existing->options,
            );
        $map = $existing is dict<_, _> ? $existing : dict[];
        $pieces = Str\split($path, '.', 2);
        $name = $pieces[0];
        $tail = $pieces[1] ?? null;
        $map[$name] = $tail is null
            ? $value
            : self::insert($map[$name] ?? null, $tail, $value);
        return $map;
    }

    private function selected(string $path): bool {
        foreach ($this->except as $skip)
            if ($path === $skip || Str\starts_with($path, $skip.'.'))
                return false;
        if (C\is_empty($this->only)) return true;
        foreach ($this->only as $include)
            if (
                $path === $include ||
                Str\starts_with($path, $include.'.') ||
                Str\starts_with($include, $path.'.')
            ) return true;
        return false;
    }

    private async function values<Tk as arraykey>(
        dict<Tk, mixed> $all,
        string $prefix,
        bool $wholeMap,
    ): Awaitable<dict<Tk, mixed>> {
        $data = dict[];
        foreach ($all as $key => $prop) {
            $name = $prefix.(string)$key;
            $options = $prop is \Laravel\Inertia\InertiaProp
                ? $prop->options
                : shape();
            $load = $options['load'] ?? \Laravel\Inertia\PropLoad::LAZY;
            if (
                $this->partial &&
                !$wholeMap &&
                $load !== \Laravel\Inertia\PropLoad::ALWAYS &&
                !$this->selected($name)
            ) continue;
            $subscription = $options['live'] ?? null;
            if ($subscription is nonnull) {
                invariant(
                    !C\is_empty($subscription['listeners']) &&
                        ($subscription['throttle'] ?? 0) >= 0 &&
                        ($options['merge'] ?? null) is null &&
                        ($options['scroll'] ?? null) is null,
                    'Invalid live prop %s',
                    $name,
                );
                foreach ($subscription['listeners'] as $listener)
                    invariant(
                        !C\is_empty($listener['events']) &&
                            $listener['channel']['name'] !== '',
                        'Live prop requires named channels and events',
                    );
                $this->live[$name] = $subscription;
            }
            $onceKey = $options['once'] ?? null;
            if ($onceKey is nonnull) {
                $this->once[$onceKey] = shape(
                    'prop' => $name,
                    'expiresAt' => $options['expires_at_ms'] ?? null,
                );
                if (
                    !$this->partial &&
                    $this->visit &&
                    C\contains($this->loaded, $onceKey)
                ) continue;
            }
            if (
                !$this->partial && $load === \Laravel\Inertia\PropLoad::DEFERRED
            ) {
                $group = $options['group'] ?? 'default';
                $keys = $this->deferred[$group] ?? vec[];
                $keys[] = $name;
                $this->deferred[$group] = $keys;
                continue;
            }
            if (
                !$this->partial && $load === \Laravel\Inertia\PropLoad::OPTIONAL
            )
                continue;
            try {
                if ($prop is \Laravel\Inertia\InertiaProp)
                    $value = await ($prop->resolve)();
                else $value = $prop;
            } catch (\Throwable $failure) {
                if (!($options['rescue'] ?? false)) throw $failure;
                $this->request->logger?->log(
                    \Hacklar\LogLevel::ERROR,
                    'Inertia prop failed',
                    dict['prop' => $name, 'exception' => \get_class($failure)],
                );
                $this->rescued[] = $name;
                continue;
            }
            if ($value is dict<_, _>)
                $value = await $this->values(
                    $value,
                    $name.'.',
                    $wholeMap || $prop is \Laravel\Inertia\InertiaProp,
                );
            $data[$key] = $value;
            $scrolling = $options['scroll'] ?? null;
            $mode = $options['merge'] ?? null;
            $path = $name;
            $nested = $options['path'] ?? '';
            if ($scrolling is nonnull) {
                $meta = $scrolling($value);
                $meta['reset'] = C\contains($this->reset, $name);
                $this->scroll[$name] = $meta;
                $mode = (
                    $this->request
                        ->headers['x-inertia-infinite-scroll-merge-intent'] ??
                    ''
                ) ===
                    'prepend'
                    ? \Laravel\Inertia\PropMerge::PREPEND
                    : \Laravel\Inertia\PropMerge::APPEND;
                $path .= '.data';
            } else if ($nested !== '') $path .= '.'.$nested;
            if ($mode is nonnull && !C\contains($this->reset, $name)) {
                $paths = $this->merge[$mode] ?? vec[];
                $paths[] = $path;
                $this->merge[$mode] = $paths;
                $match = $options['match'] ?? null;
                if ($match is nonnull) $this->matches[] = $path.'.'.$match;
            }
        }
        return $data;
    }

    private function metadata(): dict<string, mixed> {
        $meta = dict['rescuedProps' => $this->rescued];
        if ($this->deferred !== dict[])
            $meta['deferredProps'] = $this->deferred;
        if ($this->once !== dict[]) $meta['onceProps'] = $this->once;
        if ($this->live !== dict[]) $meta['liveProps'] = $this->live;
        if ($this->scroll !== dict[]) $meta['scrollProps'] = $this->scroll;
        if ($this->matches !== vec[]) $meta['matchPropsOn'] = $this->matches;
        foreach ($this->merge as $name => $paths)
            $meta[$name] = $paths;
        return $meta;
    }
}
