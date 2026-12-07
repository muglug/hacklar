namespace Illuminate\Foundation\Configuration;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Routing\{
    MiddlewarePriorityEdit,
    RouteMiddleware,
    RouteMiddlewareList,
};
use type HackCompat\MiddlewareEntry as MiddlewareHandler;
use type Hacklar\MiddlewareReference;

case type MiddlewareList = MiddlewareHandler | vec<MiddlewareHandler>;

final class Middleware {
    private vec<MiddlewareHandler> $global = vec[];
    private dict<string, MiddlewareHandler> $aliases = dict[];
    private dict<string, vec<RouteMiddleware>> $groups = dict[];
    private vec<RouteMiddleware> $priority = vec[];
    private vec<MiddlewarePriorityEdit> $prependPriority = vec[];
    private vec<MiddlewarePriorityEdit> $appendPriority = vec[];
    private vec<MiddlewareHandler> $prepends = vec[];
    private vec<MiddlewareHandler> $appends = vec[];
    private vec<MiddlewareHandler> $removals = vec[];
    private vec<(MiddlewareHandler, vec<MiddlewareHandler>)> $replacements =
        vec[];

    public function __construct(
        private vec<MiddlewareHandler> $defaults = vec[],
    ) {}

    public function prepend(MiddlewareList $middleware): this {
        $this->prepends = Vec\concat(self::wrap($middleware), $this->prepends);
        return $this;
    }

    public function append(MiddlewareList $middleware): this {
        $this->appends = Vec\concat($this->appends, self::wrap($middleware));
        return $this;
    }

    // Pass the registered middleware itself when removing or replacing an entry.
    public function remove(MiddlewareList $middleware): this {
        $this->removals = Vec\concat($this->removals, self::wrap($middleware));
        return $this;
    }

    public function replace(
        MiddlewareHandler $search,
        MiddlewareList $replace,
    ): this {
        $entry = tuple($search, self::wrap($replace));
        foreach ($this->replacements as $index => list($handler, $_value)) {
            if ($handler === $search) {
                $this->replacements[$index] = $entry;
                return $this;
            }
        }
        $this->replacements[] = $entry;
        return $this;
    }

    public function insertBefore(
        MiddlewareHandler $search,
        MiddlewareList $middleware,
    ): this {
        return $this->replace(
            $search,
            Vec\concat(self::wrap($middleware), $this->replacementFor($search)),
        );
    }

    public function insertAfter(
        MiddlewareHandler $search,
        MiddlewareList $middleware,
    ): this {
        return $this->replace(
            $search,
            Vec\concat($this->replacementFor($search), self::wrap($middleware)),
        );
    }

    public function use(vec<MiddlewareHandler> $middleware): this {
        $this->global = $middleware;
        return $this;
    }

    public function group(
        string $group,
        vec<RouteMiddleware> $middleware,
    ): this {
        $this->groups[$group] = $middleware;
        return $this;
    }

    public function alias(dict<string, MiddlewareHandler> $aliases): this {
        $this->aliases = $aliases;
        return $this;
    }

    public function priority(vec<RouteMiddleware> $priority): this {
        $this->priority = $priority;
        return $this;
    }

    public function prependToPriorityList(
        RouteMiddlewareList $before,
        RouteMiddleware $prepend,
    ): this {
        $this->prependPriority =
            self::withPriorityEdit($this->prependPriority, $before, $prepend);
        return $this;
    }

    public function appendToPriorityList(
        RouteMiddlewareList $after,
        RouteMiddleware $append,
    ): this {
        $this->appendPriority =
            self::withPriorityEdit($this->appendPriority, $after, $append);
        return $this;
    }

    public function getMiddlewarePriority(): vec<RouteMiddleware> {
        return $this->priority;
    }

    public function getMiddlewarePriorityPrepends(
    ): vec<MiddlewarePriorityEdit> {
        return $this->prependPriority;
    }

    public function getMiddlewarePriorityAppends(
    ): vec<MiddlewarePriorityEdit> {
        return $this->appendPriority;
    }

    public function getMiddlewareGroups(): dict<string, vec<RouteMiddleware>> {
        return $this->groups;
    }

    public function getMiddlewareAliases(): dict<string, MiddlewareHandler> {
        return $this->aliases;
    }

    public function getGlobalMiddleware(): vec<MiddlewareHandler> {
        $base = C\is_empty($this->global) ? $this->defaults : $this->global;
        $global = vec[];
        foreach ($base as $middleware) {
            foreach ($this->replacementFor($middleware) as $replacement) {
                $global[] = $replacement;
            }
        }

        $selected = vec[];
        foreach (
            Vec\concat($this->prepends, $global, $this->appends) as $middleware
        ) {
            if (
                C\contains($this->removals, $middleware) ||
                C\contains($selected, $middleware)
            ) continue;
            $selected[] = $middleware;
        }
        return $selected;
    }

    private static function withPriorityEdit(
        vec<MiddlewarePriorityEdit> $edits,
        RouteMiddlewareList $anchors,
        RouteMiddleware $middleware,
    ): vec<MiddlewarePriorityEdit> {
        $edit = shape(
            'anchors' => $anchors is vec<_> ? $anchors : vec[$anchors],
            'middleware' => $middleware,
        );
        foreach ($edits as $index => $existing) {
            $other = $existing['middleware'];
            $same = $middleware is MiddlewareReference &&
                $other is MiddlewareReference
                ? (
                    $middleware->isGroup() === $other->isGroup() &&
                    $middleware->name() === $other->name()
                )
                : $middleware === $other;
            if ($same) {
                $edits[$index] = $edit;
                return $edits;
            }
        }
        $edits[] = $edit;
        return $edits;
    }

    private function replacementFor(
        MiddlewareHandler $search,
    ): vec<MiddlewareHandler> {
        foreach ($this->replacements as list($handler, $replacement)) {
            if ($handler === $search) return $replacement;
        }
        return vec[$search];
    }

    private static function wrap(
        MiddlewareList $middleware,
    ): vec<MiddlewareHandler> {
        return $middleware is vec<_> ? $middleware : vec[$middleware];
    }
}
