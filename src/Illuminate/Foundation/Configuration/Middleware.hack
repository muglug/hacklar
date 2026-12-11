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
    // Edits to named groups, applied in order when the groups are read, so
    // they also reach a group defined later.
    private dict<
        string,
        vec<(function(vec<RouteMiddleware>): vec<RouteMiddleware>)>,
    > $groupEdits = dict[];

    // The rate limiter the api group throttles with, if any.
    private ?string $apiLimiter = null;
    private bool $throttleWithRedis = false;

    public function __construct(
        private vec<MiddlewareHandler> $defaults = vec[],
    ) {}

    // Configure the api group to be throttled by the named rate limiter;
    // the limiter and Redis are resolved when a request arrives.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function throttleApi(
        string $limiter = 'api',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $redis = false,
    ): this {
        $this->apiLimiter = $limiter;
        if ($redis) $this->throttleWithRedis();
        return $this;
    }

    // Configure the throttling middleware to use Redis.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function throttleWithRedis(): this {
        $this->throttleWithRedis = true;
        return $this;
    }

    // The api group's throttle middleware, as Laravel's throttle:<limiter>.
    private function apiThrottle(string $limiter): MiddlewareHandler {
        $redis = $this->throttleWithRedis;
        return (
            \Illuminate\Http\Request $request,
            \HackCompat\Handler $next,
        ) ==> {
            $limiters =
                \Illuminate\Support\Facades\RateLimiter::getFacadeRoot();
            $throttle = $redis
                ? new \Illuminate\Routing\Middleware\ThrottleRequestsWithRedis(
                    $limiters,
                    \Illuminate\Support\Facades\Redis::getFacadeRoot(),
                )
                : new \Illuminate\Routing\Middleware\ThrottleRequests(
                    $limiters,
                );
            return $throttle->handle($request, $next, $limiter);
        };
    }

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
        $groups = $this->groups;
        $limiter = $this->apiLimiter;
        // Laravel's default api group, which a group() definition replaces.
        if ($limiter is nonnull && !C\contains_key($groups, 'api'))
            $groups['api'] = vec[$this->apiThrottle($limiter)];
        foreach ($this->groupEdits as $group => $edits) {
            $middleware = $groups[$group] ?? vec[];
            foreach ($edits as $edit)
                $middleware = $edit($middleware);
            $groups[$group] = $middleware;
        }
        return $groups;
    }

    private function editGroup(
        string $group,
        (function(vec<RouteMiddleware>): vec<RouteMiddleware>) $edit,
    ): this {
        $edits = $this->groupEdits[$group] ?? vec[];
        $edits[] = $edit;
        $this->groupEdits[$group] = $edits;
        return $this;
    }

    public function appendToGroup(
        string $group,
        RouteMiddlewareList $middleware,
    ): this {
        $added = self::routeList($middleware);
        return $this->editGroup(
            $group,
            $current ==> self::unique(Vec\concat($current, $added)),
        );
    }

    public function prependToGroup(
        string $group,
        RouteMiddlewareList $middleware,
    ): this {
        $added = self::routeList($middleware);
        return $this->editGroup(
            $group,
            $current ==> self::unique(Vec\concat($added, $current)),
        );
    }

    public function removeFromGroup(
        string $group,
        RouteMiddlewareList $middleware,
    ): this {
        $removed = self::routeList($middleware);
        return $this->editGroup(
            $group,
            $current ==> Vec\filter(
                $current,
                $entry ==> !C\any($removed, $r ==> self::same($r, $entry)),
            ),
        );
    }

    public function replaceInGroup(
        string $group,
        RouteMiddleware $search,
        RouteMiddlewareList $replace,
    ): this {
        $replacement = self::routeList($replace);
        return $this->editGroup($group, $current ==> {
            $result = vec[];
            foreach ($current as $entry) {
                if (self::same($search, $entry))
                    foreach ($replacement as $new)
                        $result[] = $new;
                else
                    $result[] = $entry;
            }
            return self::unique($result);
        });
    }

    public function insertBeforeInGroup(
        string $group,
        RouteMiddleware $search,
        RouteMiddlewareList $middleware,
    ): this {
        return $this->replaceInGroup(
            $group,
            $search,
            Vec\concat(self::routeList($middleware), vec[$search]),
        );
    }

    public function insertAfterInGroup(
        string $group,
        RouteMiddleware $search,
        RouteMiddlewareList $middleware,
    ): this {
        return $this->replaceInGroup(
            $group,
            $search,
            Vec\concat(vec[$search], self::routeList($middleware)),
        );
    }

    // Laravel's web()/api() shorthands for editing those groups.
    public function web(
        vec<RouteMiddleware> $append = vec[],
        vec<RouteMiddleware> $prepend = vec[],
        vec<RouteMiddleware> $remove = vec[],
        vec<(RouteMiddleware, RouteMiddlewareList)> $replace = vec[],
    ): this {
        return $this->modifyGroup('web', $append, $prepend, $remove, $replace);
    }

    public function api(
        vec<RouteMiddleware> $append = vec[],
        vec<RouteMiddleware> $prepend = vec[],
        vec<RouteMiddleware> $remove = vec[],
        vec<(RouteMiddleware, RouteMiddlewareList)> $replace = vec[],
    ): this {
        return $this->modifyGroup('api', $append, $prepend, $remove, $replace);
    }

    protected function modifyGroup(
        string $group,
        vec<RouteMiddleware> $append,
        vec<RouteMiddleware> $prepend,
        vec<RouteMiddleware> $remove,
        vec<(RouteMiddleware, RouteMiddlewareList)> $replace,
    ): this {
        if (!C\is_empty($append)) $this->appendToGroup($group, $append);
        if (!C\is_empty($prepend)) $this->prependToGroup($group, $prepend);
        if (!C\is_empty($remove)) $this->removeFromGroup($group, $remove);
        foreach ($replace as list($search, $new))
            $this->replaceInGroup($group, $search, $new);
        return $this;
    }

    private static function routeList(
        RouteMiddlewareList $middleware,
    ): vec<RouteMiddleware> {
        return $middleware is vec<_> ? $middleware : vec[$middleware];
    }

    private static function same(RouteMiddleware $a, RouteMiddleware $b): bool {
        return $a is MiddlewareReference && $b is MiddlewareReference
            ? $a->isGroup() === $b->isGroup() && $a->name() === $b->name()
            : $a === $b;
    }

    private static function unique(
        vec<RouteMiddleware> $middleware,
    ): vec<RouteMiddleware> {
        $result = vec[];
        foreach ($middleware as $entry)
            if (!C\any($result, $kept ==> self::same($kept, $entry)))
                $result[] = $entry;
        return $result;
    }

    // Cookies EncryptCookies leaves as plain text in every instance.
    public function encryptCookies(vec<string> $except = vec[]): this {
        \Illuminate\Cookie\Middleware\EncryptCookies::except($except);
        return $this;
    }

    public function preventRequestsDuringMaintenance(
        vec<string> $except = vec[],
    ): this {
        \Illuminate\Foundation\Http\Middleware\PreventRequestsDuringMaintenance::except(
            $except,
        );
        return $this;
    }

    // Input keys TrimStrings leaves alone (wildcards allowed) and requests
    // it skips entirely.
    public function trimStrings(
        vec<string> $except = vec[],
        vec<\Illuminate\Foundation\Http\Middleware\RequestSkipCallback>
            $skipWhen = vec[],
    ): this {
        foreach ($skipWhen as $callback)
            \Illuminate\Foundation\Http\Middleware\TrimStrings::skipWhen(
                $callback,
            );
        \Illuminate\Foundation\Http\Middleware\TrimStrings::except($except);
        return $this;
    }

    // Requests ConvertEmptyStringsToNull skips.
    public function convertEmptyStringsToNull(
        vec<\Illuminate\Foundation\Http\Middleware\RequestSkipCallback>
            $except = vec[],
    ): this {
        foreach ($except as $callback)
            \Illuminate\Foundation\Http\Middleware\ConvertEmptyStringsToNull::skipWhen(
                $callback,
            );
        return $this;
    }

    // Paths every PreventRequestForgery instance skips, whether it trusts
    // only the request's origin, and whether it trusts same-site requests.
    public function preventRequestForgery(
        vec<string> $except = vec[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $originOnly = false,
        bool $allowSameSite = false,
    ): this {
        if (!C\is_empty($except))
            \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::except(
                $except,
            );
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::allowSameSite(
            $allowSameSite,
        );
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::useOriginOnly(
            $originOnly,
        );
        return $this;
    }

    public function validateCsrfTokens(vec<string> $except = vec[]): this {
        return $this->preventRequestForgery($except);
    }

    // Query parameters every ValidateSignature instance ignores.
    public function validateSignatures(vec<string> $except = vec[]): this {
        \Illuminate\Routing\Middleware\ValidateSignature::except(
            keyset($except),
        );
        return $this;
    }

    // Hosts TrustHosts accepts, plus every subdomain of the application URL
    // when $subdomains is true. Laravel also adds TrustHosts to the global
    // stack; here the application adds the middleware itself.
    public function trustHosts(
        ?\Illuminate\Http\Middleware\TrustedHosts $at = null,
        bool $subdomains = true,
    ): this {
        \Illuminate\Http\Middleware\TrustHosts::at($at, $subdomains);
        return $this;
    }

    // Proxies every TrustProxies instance trusts in place of its own.
    public function trustProxies(
        ?vec<string> $at = null,
        ?int $headers = null,
    ): this {
        if ($at is nonnull) \Illuminate\Http\Middleware\TrustProxies::at($at);
        if ($headers is nonnull)
            \Illuminate\Http\Middleware\TrustProxies::withHeaders($headers);
        return $this;
    }

    // Where Authenticate sends guests; null sends none, so they get a 401.
    public function redirectGuestsTo(
        ?\Illuminate\Auth\Middleware\AuthRedirect $redirect,
    ): this {
        \Illuminate\Auth\Middleware\Authenticate::redirectUsing($redirect);
        return $this;
    }

    // Where RedirectIfAuthenticated sends signed-in users.
    public function redirectUsersTo(
        \Illuminate\Auth\Middleware\AuthRedirect $redirect,
    ): this {
        return $this->redirectTo(null, $redirect);
    }

    // Laravel also accepts plain strings; pass ($_) ==> '/path' here.
    public function redirectTo(
        ?\Illuminate\Auth\Middleware\AuthRedirect $guests = null,
        ?\Illuminate\Auth\Middleware\AuthRedirect $users = null,
    ): this {
        if ($guests is nonnull)
            \Illuminate\Auth\Middleware\Authenticate::redirectUsing($guests);
        if ($users is nonnull)
            \Illuminate\Auth\Middleware\RedirectIfAuthenticated::redirectUsing(
                $users,
            );
        return $this;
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
            if (self::same($middleware, $existing['middleware'])) {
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
