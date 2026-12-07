namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Illuminate\Contracts\Routing\{UrlControllerAction, UrlQuery};
use type Illuminate\Contracts\Routing\UrlGenerator as UrlGeneratorContract;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Exceptions\InvalidSignatureException;

case type SignedUrlExpiration = int
    | \DateTime
    | \DateTimeImmutable
    | \DateInterval;
case type SignatureQueryIgnore = keyset<string> | (function(string): bool);
case type UrlSigningKeys = string | vec<string>;
type UrlSigningKeyResolver = (function(): UrlSigningKeys);
type UrlFormatter = (function(string, ?Route): string);
type MissingNamedRouteResolver = (function(
    string,
    dict<string, string>,
    bool,
): ?string);
type UrlRoot = shape(
    'scheme' => string,
    'authority' => string,
    'path' => string,
);

final class UrlGenerator implements UrlGeneratorContract {
    private UrlRoot $applicationRoot;
    private ?UrlRoot $forcedRoot = null;
    private ?UrlRoot $assetRoot = null;
    private ?string $forcedScheme = null;
    private string $rootControllerNamespace = '';
    private vec<string> $keys;
    private ?UrlSigningKeyResolver $keyResolver = null;
    private ?UrlFormatter $hostFormatter = null;
    private ?UrlFormatter $pathFormatter = null;
    private ?MissingNamedRouteResolver $missingNamedRouteResolver = null;
    private dict<string, string> $defaultParameters = dict[];
    public function __construct(
        string $origin,
        string $key,
        vec<string> $previous = vec[],
        private ?\Hacklar\Clock $clock = null,
    ) {
        $this->applicationRoot = self::parseRoot($origin);
        $this->keys = self::validateKeys(Vec\concat(vec[$key], $previous));
    }

    private static function validateKeys(vec<string> $keys): vec<string> {
        invariant(!C\is_empty($keys), 'A signing key is required');
        foreach ($keys as $key)
            invariant($key !== '', 'A signing key is required');
        return $keys;
    }

    public function setKeyResolver(?UrlSigningKeyResolver $keyResolver): this {
        $this->keyResolver = $keyResolver;
        return $this;
    }

    public function withKeyResolver(UrlSigningKeyResolver $keyResolver): this {
        return (clone $this)->setKeyResolver($keyResolver);
    }

    private function signingKeys(): vec<string> {
        $resolve = $this->keyResolver;
        if ($resolve is null) return $this->keys;
        $keys = $resolve();
        return self::validateKeys($keys is string ? vec[$keys] : $keys);
    }
    private function mac(string $url, string $key): string {
        return \hash_hmac('sha256', $url, $key) as string;
    }

    private static function parseRoot(string $root): UrlRoot {
        $parts = Regex\first_match(
            $root,
            re'~^(?<scheme>https?)://(?<authority>(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?)(?<path>(?:/[^\x00-\x20\x7f?#\\\\]*)?)$~D',
        );
        invariant($parts is nonnull, 'Expected an absolute HTTP URL root');
        return shape(
            'scheme' => $parts['scheme'],
            'authority' => $parts['authority'],
            'path' => Str\trim_right($parts['path'], '/'),
        );
    }

    private function rootForRoute(
        Route $route,
        dict<string, string> $parameters,
    ): UrlRoot {
        $domain = $route->resolveDomain($parameters);
        $root = $this->forcedRoot ?? $this->applicationRoot;
        if ($domain is null) return $root;
        $port = Regex\first_match($root['authority'], re'/:[0-9]+$/D');
        $root['authority'] = $domain.($port[0] ?? '');
        $root['path'] = '';
        return $root;
    }

    public function full(Request $request): string {
        return $request->fullUrl();
    }

    public function current(Request $request): string {
        $path = Str\split($request->path, '?', 2)[0];
        return $this->format($this->formatRoot($this->formatScheme()), $path);
    }

    public function to(
        string $path,
        vec<string> $extra = vec[],
        ?bool $secure = null,
    ): string {
        if ($this->isValidUrl($path)) return $path;
        list($target, $query, $fragment) = self::splitTarget($path);
        $segments = Vec\map($extra, \rawurlencode<>);
        return $this->format(
            $this->formatRoot($this->formatScheme($secure)),
            $target.'/'.Str\join($segments, '/'),
        ).
            ($query is null ? '' : '?'.$query).
            $fragment;
    }

    public function query(
        string $path,
        UrlQuery $query = dict[],
        vec<string> $extra = vec[],
        ?bool $secure = null,
    ): string {
        list($target, $original, $fragment) = self::splitTarget($path);
        $parsed = dict[];
        \parse_str($original ?? '', inout $parsed);
        $existing = $parsed is dict<_, _> ? $parsed : dict[];
        $encoded = \http_build_query(
            \array_merge($existing, $query),
            '',
            '&',
            \PHP_QUERY_RFC3986,
        );
        return $this->to(
            $target.($encoded === '' ? '' : '?'.$encoded).$fragment,
            $extra,
            $secure,
        );
    }

    private static function splitTarget(
        string $url,
    ): (string, ?string, string) {
        $parts = Str\split($url, '#', 2);
        $target = Str\split($parts[0], '?', 2);
        return tuple(
            $target[0],
            $target[1] ?? null,
            C\count($parts) === 2 ? '#'.$parts[1] : '',
        );
    }

    public function secure(
        string $path,
        vec<string> $parameters = vec[],
    ): string {
        return $this->to($path, $parameters, true);
    }

    public function asset(string $path, ?bool $secure = null): string {
        if ($this->isValidUrl($path)) return $path;
        $asset = $this->assetRoot;
        $root = $asset is nonnull
            ? $asset['scheme'].'://'.$asset['authority'].$asset['path']
            : $this->formatRoot($this->formatScheme($secure));
        return self::removeIndex($root).'/'.Str\trim($path, '/');
    }

    public function secureAsset(string $path): string {
        return $this->asset($path, true);
    }

    public function assetFrom(
        string $root,
        string $path,
        ?bool $secure = null,
    ): string {
        return self::removeIndex(
            $this->formatRoot($this->formatScheme($secure), $root),
        ).
            '/'.
            Str\trim($path, '/');
    }

    private static function removeIndex(string $root): string {
        return Str\strip_suffix($root, '/index.php');
    }

    public function isValidUrl(string $path): bool {
        return Regex\matches(
            $path,
            re'~^(?:\#|//|https?://|(?:mailto|tel|sms):)~',
        ) ||
            \filter_var($path, \FILTER_VALIDATE_URL) is string;
    }

    public function useAssetOrigin(?string $root): void {
        $this->assetRoot =
            $root is null || $root === '' ? null : self::parseRoot($root);
    }

    public function useOrigin(?string $root): void {
        $this->forceRootUrl($root);
    }

    public function forceRootUrl(?string $root): void {
        $this->forcedRoot =
            $root is null || $root === '' ? null : self::parseRoot($root);
    }

    public function forceScheme(?string $scheme): void {
        invariant(
            $scheme is null || $scheme === 'http' || $scheme === 'https',
            'Expected an HTTP URL scheme',
        );
        $this->forcedScheme = $scheme;
    }

    public function forceHttps(bool $force = true): void {
        if ($force) $this->forceScheme('https');
    }

    public function formatScheme(?bool $secure = null): string {
        return (
            $secure is nonnull
                ? ($secure ? 'https' : 'http')
                : ($this->forcedScheme ?? $this->applicationRoot['scheme'])
        ).
            '://';
    }

    public function formatRoot(string $scheme, ?string $root = null): string {
        invariant(
            $scheme === 'http://' || $scheme === 'https://',
            'Expected an HTTP URL scheme prefix',
        );
        $parts = $root is null
            ? ($this->forcedRoot ?? $this->applicationRoot)
            : self::parseRoot($root);
        return $scheme.$parts['authority'].$parts['path'];
    }

    public function format(
        string $root,
        string $path,
        ?Route $route = null,
    ): string {
        return Str\trim_right(
            $this->formattedRoot($root, $route).
            $this->formattedPath('/'.Str\trim($path, '/'), $route),
            '/',
        );
    }

    public function formatHostUsing(?UrlFormatter $callback): this {
        $this->hostFormatter = $callback;
        return $this;
    }

    public function formatPathUsing(?UrlFormatter $callback): this {
        $this->pathFormatter = $callback;
        return $this;
    }

    public function pathFormatter(): UrlFormatter {
        return
            $this->pathFormatter ?? ((string $path, ?Route $_route) ==> $path);
    }

    private function formattedRoot(string $root, ?Route $route): string {
        $format = $this->hostFormatter;
        if ($format is null) return $root;
        $parts = self::parseRoot($format($root, $route));
        return $parts['scheme'].'://'.$parts['authority'].$parts['path'];
    }

    private function formattedPath(string $path, ?Route $route): string {
        $format = $this->pathFormatter;
        if ($format is null) return $path;
        $formatted = $format($path, $route);
        invariant(
            Str\starts_with($formatted, '/') &&
                !Str\starts_with($formatted, '//') &&
                !Regex\matches($formatted, re'~[\x00-\x20\x7f?#\\\\]~'),
            'A URL path formatter must return a rooted path without a query or fragment',
        );
        return $formatted;
    }

    public static function previous(
        Request $request,
        ?string $fallback = null,
    ): string {
        return self::localTarget($request, $request->header('referer')) ??
            self::localTarget($request, $request->session?->previousUrl()) ??
            self::localTarget($request, $fallback) ??
            '/';
    }

    public static function previousPath(
        Request $request,
        ?string $fallback = null,
    ): string {
        list($path, $_query, $_fragment) =
            self::splitTarget(self::previous($request, $fallback));
        $path = Str\trim_right($path, '/');
        return $path === '' ? '/' : $path;
    }

    public static function localTarget(
        Request $request,
        ?string $target,
    ): ?string {
        if (
            $target is null || Regex\matches($target, re'/[\x00-\x20\x7f\\\\]/')
        ) return null;
        if (!Str\starts_with($target, '/')) {
            $target = self::sameOriginPath($request, $target);
            if ($target is null) return null;
        }

        $path =
            \rawurldecode(Str\split(Str\split($target, '?', 2)[0], '#', 2)[0]);
        return Str\starts_with($path, '/') &&
            !Str\starts_with($path, '//') &&
            !Regex\matches($path, re'/[\x00-\x20\x7f\\\\]/')
            ? $target
            : null;
    }

    private static function sameOriginPath(
        Request $request,
        string $target,
    ): ?string {
        $parts = self::urlParts($target);
        $origin = self::urlParts($request->schemeAndHttpHost());
        if ($parts is null || $origin is null) return null;

        $scheme = $parts['scheme'] ?? null;
        $host = $parts['host'] ?? null;
        $originScheme = $origin['scheme'] ?? null;
        if (
            !($scheme is string) ||
            !($host is string) ||
            Str\lowercase($scheme) !== $originScheme ||
            Str\lowercase($host) !== ($origin['host'] ?? null) ||
            C\contains_key($parts, 'user') ||
            C\contains_key($parts, 'pass')
        ) return null;

        $defaultPort = $originScheme === 'https' ? 443 : 80;
        if (
            ($parts['port'] ?? $defaultPort) !==
                ($origin['port'] ?? $defaultPort)
        ) return null;
        $path = ($parts['path'] ?? '/') as string;
        $query = $parts['query'] ?? null;
        $fragment = $parts['fragment'] ?? null;
        if ($query is string) $path .= '?'.$query;
        if ($fragment is string) $path .= '#'.$fragment;
        return $path;
    }

    private static function urlParts(string $url): ?dict<arraykey, mixed> {
        $parsed = \parse_url($url);
        return $parsed is dict<_, _> ? $parsed : null;
    }

    public function route(
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        $route = $router->findRouteByName($name);
        return $route is nonnull
            ? $this->toRoute($route, $parameters, $absolute)
            : $this->resolveMissingRoute($name, $parameters, $absolute);
    }

    public function resolveMissingNamedRoutesUsing(
        ?MissingNamedRouteResolver $resolver,
    ): this {
        $this->missingNamedRouteResolver = $resolver;
        return $this;
    }

    private function resolveMissingRoute(
        string $name,
        dict<string, string> $parameters,
        bool $absolute,
    ): string {
        $resolve = $this->missingNamedRouteResolver;
        $url =
            $resolve is null ? null : $resolve($name, $parameters, $absolute);
        if ($url is nonnull) return $url;
        throw new \OutOfBoundsException('Unknown route '.$name);
    }

    public function toRoute(
        Route $route,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        return $this->routeUrl($route, $parameters, $absolute, dict[], false);
    }

    public function action(
        Router $router,
        UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        $route = $router->getRouteByAction($this->formatAction($action));
        return $this->toRoute($route, $parameters, $absolute);
    }

    private function formatAction(UrlControllerAction $action): string {
        if (!($action is string)) return (string)$action[0].'@'.$action[1];
        if (
            $this->rootControllerNamespace !== '' &&
            !Str\starts_with($action, '\\')
        )
            return $this->rootControllerNamespace.'\\'.$action;
        return Str\trim($action, '\\');
    }

    public function getRootControllerNamespace(): string {
        return $this->rootControllerNamespace;
    }

    public function setRootControllerNamespace(string $rootNamespace): this {
        $this->rootControllerNamespace = Str\trim($rootNamespace, '\\');
        return $this;
    }

    public function defaults(dict<string, string> $defaults): void {
        $this->defaultParameters =
            Dict\merge($this->defaultParameters, $defaults);
    }

    public function getDefaultParameters(): dict<string, string> {
        return $this->defaultParameters;
    }

    public function signedRoute(
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        ?SignedUrlExpiration $expiration = null,
        bool $absolute = true,
        dict<string, string> $query = dict[],
    ): string {
        foreach (Vec\keys(Dict\merge($parameters, $query)) as $key) {
            invariant(
                $key !== 'expires' && $key !== 'signature',
                'Signed URL parameter %s is reserved',
                $key,
            );
        }
        if ($expiration is nonnull && $expiration !== 0)
            $query['expires'] = (string)$this->availableAt($expiration);
        $route = $router->findRouteByName($name);
        if ($route is null) {
            $parameters = Dict\sort_by_key(Dict\merge($parameters, $query));
            $unsigned =
                $this->resolveMissingRoute($name, $parameters, $absolute);
            $parameters['signature'] =
                $this->mac($unsigned, $this->signingKeys()[0]);
            return $this->resolveMissingRoute($name, $parameters, $absolute);
        }
        $url = $this->routeUrl($route, $parameters, $absolute, $query, true);
        return $url.
            (Str\contains($url, '?') ? '&' : '?').
            'signature='.
            $this->mac($url, $this->signingKeys()[0]);
    }

    public function temporarySignedRoute(
        Router $router,
        string $name,
        SignedUrlExpiration $expiration,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        return $this->signedRoute(
            $router,
            $name,
            $parameters,
            $expiration,
            $absolute,
        );
    }

    private function routeUrl(
        Route $route,
        dict<string, string> $parameters,
        bool $absolute,
        dict<string, string> $query,
        bool $signed,
    ): string {
        $names = keyset($route->parameterNames());
        $routeParameters = dict[];
        foreach ($names as $key) {
            $binding = $route->bindingFieldFor($key);
            $defaultKey = $binding is null ? $key : $key.':'.$binding;
            $value = $parameters[$key] ?? '';
            if ($value === '')
                $value = $this->defaultParameters[$defaultKey] ??
                    $this->defaultParameters[$key] ??
                    '';
            if ($value !== '') $routeParameters[$key] = $value;
        }
        foreach ($parameters as $key => $value) {
            if (!C\contains($names, $key) && !C\contains_key($query, $key))
                $query[$key] = $value;
        }

        $root = $this->rootForRoute($route, $routeParameters);
        $origin = $this->formattedRoot(
            $this->formatScheme().$root['authority'].$root['path'],
            $route,
        );
        $path = $this->formattedPath(
            Router::pathForRoute($route, $routeParameters),
            $route,
        );
        $url = $absolute ? $origin.$path : $path;
        $keys = Vec\keys($query);
        if ($signed) $keys = Vec\sort($keys);
        $pairs = vec[];
        foreach ($keys as $key) {
            invariant(
                !$signed || self::canonicalQueryName($key),
                'Invalid signed URL parameter',
            );
            $pairs[] = \rawurlencode($key).'='.\rawurlencode($query[$key]);
        }
        return C\is_empty($pairs) ? $url : $url.'?'.Str\join($pairs, '&');
    }

    private function availableAt(SignedUrlExpiration $expiration): int {
        if ($expiration is int) {
            $now = $this->now();
            invariant(
                ($expiration <= 0 || $now <= \PHP_INT_MAX - $expiration) &&
                    ($expiration >= 0 || $now >= \PHP_INT_MIN - $expiration),
                'Signed URL expiration is out of range',
            );
            return $now + $expiration;
        }
        if ($expiration is \DateInterval) {
            $now = $this->clock?->now() ?? new \DateTimeImmutable();
            return $now->add($expiration)->getTimestamp();
        }
        return $expiration->getTimestamp();
    }

    private function now(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public function hasValidSignature(
        Request $request,
        bool $absolute = true,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        return $this->hasCorrectSignature($request, $absolute, $ignoreQuery) &&
            $this->signatureHasNotExpired($request);
    }

    public function hasValidRelativeSignature(
        Request $request,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        return $this->hasValidSignature($request, false, $ignoreQuery);
    }

    public function verify(
        Request $request,
        SignatureQueryIgnore $ignore = keyset[],
        bool $absolute = true,
    ): void {
        if (!$this->hasCorrectSignature($request, $absolute, $ignore))
            throw new InvalidSignatureException();
        list($valid, $expires) = self::expiresAt($request);
        if (!$valid) throw new InvalidSignatureException();
        if ($expires is nonnull && $expires < $this->now())
            throw new InvalidSignatureException('This link has expired');
    }

    public function hasCorrectSignature(
        Request $request,
        bool $absolute = true,
        SignatureQueryIgnore $ignoreQuery = keyset[],
    ): bool {
        $origin = $absolute ? $this->requestOrigin($request) : '';
        if ($origin is null) return false;
        $kept = vec[];
        $signature = null;
        foreach (Str\split($request->rawQuery, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            $key = $parts[0];
            if ($key === 'signature') {
                $value = $parts[1] ?? '';
                if (
                    $signature is nonnull ||
                    !Regex\matches($value, re'/^[a-f0-9]{64}$/D')
                )
                    return false;
                $signature = $value;
                continue;
            }
            if ($key !== 'expires' && self::ignores($ignoreQuery, $key)) {
                // Noncanonical names can be normalized to different request parameters.
                if (!self::canonicalQueryName($key)) return false;
                continue;
            }
            $kept[] = $pair;
        }
        if ($signature is null) return false;
        $url = $origin.$request->path;
        if (!C\is_empty($kept)) $url .= '?'.Str\join($kept, '&');
        foreach ($this->signingKeys() as $key)
            if (\hash_equals($this->mac($url, $key), $signature)) return true;
        return false;
    }

    private function requestOrigin(Request $request): ?string {
        $route = $request->route();
        $root = $route is nonnull && $route->getDomain() is nonnull
            ? $this->rootForRoute($route, $route->originalParameters())
            : ($this->forcedRoot ?? $this->applicationRoot);
        $origin = self::parseRoot(
            $this->formattedRoot(
                $this->formatScheme().$root['authority'].$root['path'],
                $route,
            ),
        );
        if (
            Str\lowercase($request->header('host') ?? '') !==
                Str\lowercase($origin['authority']) ||
            $origin['scheme'] !== $request->scheme
        ) return null;
        return $origin['scheme'].'://'.$origin['authority'];
    }

    public function signatureHasNotExpired(Request $request): bool {
        list($valid, $expires) = self::expiresAt($request);
        return $valid && ($expires is null || $expires >= $this->now());
    }

    private static function expiresAt(Request $request): (bool, ?int) {
        $expires = null;
        foreach (Str\split($request->rawQuery, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            if ($parts[0] !== 'expires') continue;
            $value = $parts[1] ?? '';
            if ($expires is nonnull || (string)(int)$value !== $value)
                return tuple(false, null);
            $expires = (int)$value;
        }
        return tuple(true, $expires);
    }

    private static function ignores(
        SignatureQueryIgnore $ignore,
        string $key,
    ): bool {
        return $ignore is keyset<_> ? C\contains($ignore, $key) : $ignore($key);
    }

    private static function canonicalQueryName(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z_][A-Za-z_0-9-]*$/D');
    }
}
