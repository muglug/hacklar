namespace Illuminate\Support;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type HackCompat\Uri\ParsedUri;
use type Hacklar\DataPath;
use type Illuminate\Contracts\Routing\{UrlControllerAction, UrlGenerator};
use type Illuminate\Http\RedirectResponse;
use type Illuminate\Routing\{Router, SignedUrlExpiration};

// A URI component as Laravel takes it: a string or a Stringable.
case type UriString = string | \StringishObject;

// What Laravel's URL generator resolver returns: the generator, with the
// router this port's generator contract takes for named routes and
// actions.
type UriUrlGeneratorResolver = (function(): (UrlGenerator, Router));

/**
 * Laravel's Illuminate\Support\Uri: an immutable URI with fluent
 * accessors and modifiers. League\Uri\Uri is replaced by
 * HackCompat\Uri\ParsedUri, which follows League's parsing and component
 * encoding. Laravel's static URL generator resolver is a typed closure
 * that also returns the router, which this port's UrlGenerator contract
 * takes for route(), signedRoute() and action(); route names are
 * strings, not BackedEnums. redirect() returns a RedirectResponse.
 * withQuery() does not unwrap
 * UrlRoutable values, which the project does not have.
 *
 * Laravel's Conditionable when() and unless() return the callback's
 * result, or this URI when it returns null, as Stringable's do; tap()
 * takes a callback (no higher-order proxy); dump() writes with var_dump.
 * Macroable is left out.
 */
final class Uri
    implements
        \Illuminate\Contracts\Support\Htmlable,
        \Illuminate\Contracts\Support\Responsable,
        \JsonSerializable,
        \StringishObject {
    use \Illuminate\Support\Traits\Dumpable;
    use \Illuminate\Support\Traits\Tappable;

    private ParsedUri $uri;

    private static ?UriUrlGeneratorResolver $urlGeneratorResolver = null;

    // Create a new parsed URI instance.
    public function __construct(UriString $uri = '') {
        $this->uri = $uri is ParsedUri
            ? $uri
            : ParsedUri::new(
                self::normalizeAuthorityBackslashes(self::string($uri)),
            );
    }

    // Convert backslashes delimiting the URI authority into forward
    // slashes, as browsers do.
    protected static function normalizeAuthorityBackslashes(
        string $uri,
    ): string {
        if (!Str\contains($uri, '\\')) return $uri;
        $matches = Regex\first_match(
            $uri,
            re"/^((?:https?|wss?|ftp):)([\/\\\\]+)([^\/\\\\?#]*)(\\\\?)/i",
        );
        if ($matches is null) return $uri;
        return $matches[1].
            (Str\contains($matches[2], '\\') ? '//' : $matches[2]).
            $matches[3].
            ($matches[4] === '' ? '' : '/').
            Str\slice($uri, Str\length($matches[0]));
    }

    private static function string(UriString $value): string {
        return $value is string ? $value : $value->__toString();
    }

    // Create a new URI instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function of(UriString $uri = ''): Uri {
        return new Uri($uri);
    }

    private static function urlGenerator(): (UrlGenerator, Router) {
        $resolver = self::$urlGeneratorResolver;
        invariant($resolver is nonnull, 'No URL generator resolver is set.');
        return $resolver();
    }

    // Get a URI instance of an absolute URL for the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function to(string $path): Uri {
        return new Uri(self::urlGenerator()[0]->to($path));
    }

    // Get a URI instance for a named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function route(
        string $name,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): Uri {
        list($generator, $router) = self::urlGenerator();
        return
            new Uri($generator->route($router, $name, $parameters, $absolute));
    }

    // Create a signed route URI instance for a named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function signedRoute(
        string $name,
        dict<string, string> $parameters = dict[],
        ?SignedUrlExpiration $expiration = null,
        bool $absolute = true,
    ): Uri {
        list($generator, $router) = self::urlGenerator();
        return new Uri(
            $generator->signedRoute(
                $router,
                $name,
                $parameters,
                $expiration,
                $absolute,
            ),
        );
    }

    // Create a temporary signed route URI instance for a named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function temporarySignedRoute(
        string $name,
        SignedUrlExpiration $expiration,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): Uri {
        return self::signedRoute($name, $parameters, $expiration, $absolute);
    }

    // Get a URI instance for a controller action.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function action(
        UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): Uri {
        list($generator, $router) = self::urlGenerator();
        return new Uri(
            $generator->action($router, $action, $parameters, $absolute),
        );
    }

    // Get the URI's authority.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function authority(): ?string {
        return $this->uri->getAuthority();
    }

    // Get the URI's scheme.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function scheme(): ?string {
        return $this->uri->getScheme();
    }

    // Get the user from the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function user(bool $withPassword = false): ?string {
        return $withPassword
            ? $this->uri->getUserInfo()
            : $this->uri->getUsername();
    }

    // Get the password from the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function password(): ?string {
        return $this->uri->getPassword();
    }

    // Get the URI's host.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function host(): ?string {
        return $this->uri->getHost();
    }

    // Get the URI's port.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function port(): ?int {
        return $this->uri->getPort();
    }

    // Get the URI's origin. Opaque origins, such as those of relative or
    // "mailto:" URIs, are returned as null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function origin(): ?string {
        return $this->uri->getOrigin();
    }

    // Get the URI's path. Empty or missing paths are returned as a single
    // "/".
    public function path(): string {
        $path = Str\trim($this->uri->getPath(), '/');
        return $path === '' ? '/' : $path;
    }

    // Get the URI's path segments. Empty or missing paths are returned as
    // an empty collection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pathSegments(): \Illuminate\Support\Collection<int, string> {
        $path = $this->path();
        return $path === '/'
            ? new \Illuminate\Support\Collection(vec[])
            : new \Illuminate\Support\Collection(Str\split($path, '/'));
    }

    // Get the URI's query string.
    public function query(): UriQueryString {
        return new UriQueryString($this);
    }

    // Get the URI's fragment.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function fragment(): ?string {
        return $this->uri->getFragment();
    }

    // Specify the scheme of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withScheme(UriString $scheme): Uri {
        return new Uri($this->uri->withScheme(self::string($scheme)));
    }

    // Specify the user and password for the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withUser(
        ?UriString $user,
        ?UriString $password = null,
    ): Uri {
        return new Uri(
            $this->uri->withUserInfo(
                $user is null ? null : self::string($user),
                $password is null ? null : self::string($password),
            ),
        );
    }

    // Specify the host of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withHost(UriString $host): Uri {
        return new Uri($this->uri->withHost(self::string($host)));
    }

    // Specify the port of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withPort(?int $port): Uri {
        return new Uri($this->uri->withPort($port));
    }

    // Specify the path of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withPath(UriString $path): Uri {
        return
            new Uri($this->uri->withPath(Str::start(self::string($path), '/')));
    }

    // Merge new query parameters into the URI; dotted keys set nested
    // parameters.
    public function withQuery(
        dict<arraykey, mixed> $query,
        bool $merge = true,
    ): Uri {
        $newQuery = $merge ? $this->query()->all() : dict[];
        foreach ($query as $key => $value) {
            Arr::set(inout $newQuery, $key, $value);
        }
        $string = Arr::query($newQuery);
        return new Uri($this->uri->withQuery($string === '' ? null : $string));
    }

    // Merge new query parameters into the URI if they are not already in
    // the query string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withQueryIfMissing(dict<arraykey, mixed> $query): Uri {
        $currentQuery = $this->query();
        foreach ($query as $key => $_) {
            if (!$currentQuery->missing($key)) Arr::forget(inout $query, $key);
        }
        return $this->withQuery($query);
    }

    // Push a value onto the end of a query string parameter that is a
    // list. A list keeps one of each value (compared strictly, where
    // PHP's array_unique compares as strings).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pushOntoQuery(string $key, mixed $value): Uri {
        $currentValue = DataPath::get($this->query()->all(), $key);
        $values = Arr::wrap($value);
        if ($currentValue is dict<_, _> || $currentValue is vec<_>) {
            $current = dict($currentValue);
            if (Vec\keys($current) === Vec\range(0, C\count($current) - 1)) {
                $list = vec[];
                foreach (Vec\concat(vec($current), vec($values)) as $item) {
                    if (!C\contains($list, $item)) $list[] = $item;
                }
                $new = $list;
            } else {
                $new = self::spread($current, $values);
            }
        } else if ($currentValue is nonnull) {
            $new = self::spread(dict[0 => $currentValue], $values);
        } else {
            $new = $values;
        }
        return $this->withQuery(dict[$key => $new]);
    }

    // PHP's [...$first, ...$second]: int keys are renumbered and string
    // keys overwrite.
    private static function spread(
        dict<arraykey, mixed> $first,
        dict<arraykey, mixed> $second,
    ): dict<arraykey, mixed> {
        $result = dict[];
        $index = 0;
        foreach (vec[$first, $second] as $items) {
            foreach ($items as $key => $item) {
                if ($key is int) {
                    $result[$index] = $item;
                    $index++;
                } else {
                    $result[$key] = $item;
                }
            }
        }
        return $result;
    }

    // Remove the given query parameters from the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutQuery(KeyOrKeys $keys): Uri {
        return $this->replaceQuery(Arr::except($this->query()->all(), $keys));
    }

    // Specify new query parameters for the URI.
    public function replaceQuery(dict<arraykey, mixed> $query): Uri {
        return $this->withQuery($query, false);
    }

    // Specify the fragment of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withFragment(string $fragment): Uri {
        return new Uri($this->uri->withFragment($fragment));
    }

    // Remove the fragment from the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutFragment(): Uri {
        return new Uri($this->uri->withFragment(null));
    }

    // Create a redirect HTTP response for the given URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirect(
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return new RedirectResponse($this->value(), $status, $headers);
    }

    // Get the URI as a Stringable instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toStringable(): Stringable {
        return new Stringable($this->value());
    }

    // Get the URI as a string of HTML.
    public function toHtml(): string {
        return $this->value();
    }

    // Get the decoded string representation of the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function decode(): string {
        $query = $this->query();
        if (C\is_empty($query->toArray())) return $this->value();
        return Str::replace($query->value(), $query->decode(), $this->value())
            as string;
    }

    // Get the string representation of the URI.
    public function value(): string {
        return $this->toString();
    }

    // Get the string representation of the URI.
    public function toString()[]: string {
        return $this->uri->toString();
    }

    // Determine if the URI is currently an empty string.
    public function isEmpty(): bool {
        return Str\trim($this->value()) === '';
    }

    // Determine if the URI is not an empty string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    // Set the URL generator resolver.
    public static function setUrlGeneratorResolver(
        UriUrlGeneratorResolver $urlGeneratorResolver,
    ): void {
        self::$urlGeneratorResolver = $urlGeneratorResolver;
    }

    // Get the underlying URI instance.
    public function getUri(): ParsedUri {
        return $this->uri;
    }

    // Convert the object into a value that is JSON serializable.
    public function jsonSerialize(): string {
        return $this->value();
    }

    // Get the string representation of the URI.
    public function __toString(): string {
        return $this->toString();
    }

    // Create a redirect response to the URI.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toResponse(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Http\Request $request,
    ): \Illuminate\Http\Response {
        return new RedirectResponse($this->value());
    }

    // Laravel's Conditionable: the callback's result for a truthy value
    // (otherwise the default's), or this URI when that is null.
    public function when(
        mixed $value = null,
        ?(function(Uri, mixed): ?Uri) $callback = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Uri, mixed): ?Uri) $default = null,
    ): Uri {
        $run = self::truthy($value) ? $callback : $default;
        if ($run is null) return $this;
        return $run($this, $value) ?? $this;
    }

    // when() with the condition reversed.
    public function unless(
        mixed $value = null,
        ?(function(Uri, mixed): ?Uri) $callback = null,
        ?(function(Uri, mixed): ?Uri) $default = null,
    ): Uri {
        $run = self::truthy($value) ? $default : $callback;
        if ($run is null) return $this;
        return $run($this, $value) ?? $this;
    }

    // Writes the URI and any extra values to standard output, as
    // Laravel's dump() does through VarDumper.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(mixed ...$args): this {
        \var_dump($this->value());
        foreach ($args as $arg)
            \var_dump($arg);
        return $this;
    }

    // PHP truthiness.
    private static function truthy(mixed $value): bool {
        if ($value is null || $value === false) return false;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !C\is_empty($value);
        return true;
    }
}
