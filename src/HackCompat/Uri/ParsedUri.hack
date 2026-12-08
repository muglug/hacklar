namespace HackCompat\Uri;

use namespace HH\Lib\{C, Regex, Str};

/**
 * The part of League\Uri\Uri that Laravel's Illuminate\Support\Uri uses:
 * an immutable RFC 3986 URI, parsed by the RFC's appendix B split, with
 * League's normalization applied to every component it is built from.
 * The scheme and host are lowercased, a scheme's default port is dropped,
 * and user info, path, query and fragment are percent-encoded by
 * Encoder's rules. A null component is absent, which differs from an
 * empty one: "?" is an empty query. Left out of League: IDN hosts, host
 * and IP validation, and percent-encoding normalization.
 */
final class ParsedUri implements \StringishObject {
    // League's Uri::SCHEME_DEFAULT_PORT for the schemes with a port.
    const dict<string, int> DEFAULT_PORTS = dict[
        'ftp' => 21,
        'gopher' => 70,
        'http' => 80,
        'https' => 443,
        'ws' => 80,
        'wss' => 443,
    ];

    // WHATWG's special schemes with a tuple origin; "file" is opaque.
    const keyset<string> ORIGIN_SCHEMES =
        keyset['ftp', 'http', 'https', 'ws', 'wss'];

    private ?string $scheme;
    private ?string $userInfo;
    private ?string $host;
    private ?int $port;
    private string $path;
    private ?string $query;
    private ?string $fragment;

    private function __construct(
        ?string $scheme,
        ?string $userInfo,
        ?string $host,
        ?int $port,
        string $path,
        ?string $query,
        ?string $fragment,
    ) {
        if ($scheme is nonnull) {
            if (!Regex\matches($scheme, re"/^[A-Za-z][A-Za-z0-9+\-.]*$/"))
                throw new \InvalidArgumentException(
                    'The scheme `'.$scheme.'` is invalid.',
                );
            $scheme = Str\lowercase($scheme);
        }
        if ($host is null && ($userInfo is nonnull || $port is nonnull))
            throw new \InvalidArgumentException(
                'A URI without a host cannot have user info or a port.',
            );
        if ($port is nonnull && ($port < 0 || $port > 65535))
            throw new \InvalidArgumentException(
                'The port `'.$port.'` is invalid.',
            );
        if ($host is nonnull && $path !== '' && !Str\starts_with($path, '/'))
            throw new \InvalidArgumentException(
                'The path of a URI with an authority must be empty or start with "/".',
            );
        $this->scheme = $scheme;
        $this->userInfo = $userInfo;
        $this->host = $host is null ? null : Str\lowercase($host);
        $this->port = $port is nonnull &&
            $scheme is nonnull &&
            (self::DEFAULT_PORTS[$scheme] ?? null) === $port
            ? null
            : $port;
        $this->path = Encoder::encodePath($path);
        $this->query =
            $query is null ? null : Encoder::encodeQueryOrFragment($query);
        $this->fragment = $fragment is null
            ? null
            : Encoder::encodeQueryOrFragment($fragment);
    }

    // Parse a URI reference, as League's Uri::new does.
    public static function new(string $uri = ''): ParsedUri {
        $fragment = null;
        $hash = Str\search($uri, '#');
        if ($hash is nonnull) {
            $fragment = Str\slice($uri, $hash + 1);
            $uri = Str\slice($uri, 0, $hash);
        }
        $query = null;
        $question = Str\search($uri, '?');
        if ($question is nonnull) {
            $query = Str\slice($uri, $question + 1);
            $uri = Str\slice($uri, 0, $question);
        }
        $scheme = null;
        $match = Regex\first_match($uri, re"/^([^:\/?#]+):/");
        if ($match is nonnull) {
            $scheme = $match[1];
            $uri = Str\slice($uri, Str\length($match[0]));
        }
        $userInfo = null;
        $host = null;
        $port = null;
        if (Str\starts_with($uri, '//')) {
            $slash = Str\search($uri, '/', 2);
            $authority = $slash is null
                ? Str\slice($uri, 2)
                : Str\slice($uri, 2, $slash - 2);
            $uri = $slash is null ? '' : Str\slice($uri, $slash);
            $at = Str\search_last($authority, '@');
            if ($at is nonnull) {
                $userInfo = self::encodeUserInfo(Str\slice($authority, 0, $at));
                $authority = Str\slice($authority, $at + 1);
            }
            $colon = Str\search_last($authority, ':');
            $bracket = Str\search_last($authority, ']');
            if ($colon is nonnull && ($bracket is null || $colon > $bracket)) {
                $digits = Str\slice($authority, $colon + 1);
                $authority = Str\slice($authority, 0, $colon);
                if ($digits !== '') {
                    if (!Regex\matches($digits, re"/^[0-9]+$/"))
                        throw new \InvalidArgumentException(
                            'The port `'.$digits.'` is invalid.',
                        );
                    $port = (int)$digits;
                }
            }
            $host = $authority;
        }
        return new ParsedUri(
            $scheme,
            $userInfo,
            $host,
            $port,
            $uri,
            $query,
            $fragment,
        );
    }

    // Raw user info split at its first ":" into an encoded user and
    // password.
    private static function encodeUserInfo(string $userInfo): string {
        $colon = Str\search($userInfo, ':');
        return $colon is null
            ? Encoder::encodeUser($userInfo)
            : Encoder::encodeUser(Str\slice($userInfo, 0, $colon)).
            ':'.
            Encoder::encodePassword(Str\slice($userInfo, $colon + 1));
    }

    public function getScheme(): ?string {
        return $this->scheme;
    }

    public function getUserInfo(): ?string {
        return $this->userInfo;
    }

    public function getUsername(): ?string {
        $userInfo = $this->userInfo;
        if ($userInfo is null) return null;
        $colon = Str\search($userInfo, ':');
        return $colon is null ? $userInfo : Str\slice($userInfo, 0, $colon);
    }

    public function getPassword(): ?string {
        $userInfo = $this->userInfo;
        if ($userInfo is null) return null;
        $colon = Str\search($userInfo, ':');
        return $colon is null ? null : Str\slice($userInfo, $colon + 1);
    }

    public function getHost(): ?string {
        return $this->host;
    }

    public function getPort(): ?int {
        return $this->port;
    }

    public function getAuthority()[]: ?string {
        $host = $this->host;
        if ($host is null) return null;
        $userInfo = $this->userInfo;
        $port = $this->port;
        return ($userInfo is null ? '' : $userInfo.'@').
            $host.
            ($port is null ? '' : ':'.$port);
    }

    // The scheme, host and port of a URI with a tuple origin (WHATWG's
    // special schemes other than "file"), otherwise null.
    public function getOrigin(): ?string {
        $scheme = $this->scheme;
        $host = $this->host;
        if (
            $scheme is null ||
            $host is null ||
            $host === '' ||
            !C\contains_key(self::ORIGIN_SCHEMES, $scheme)
        ) return null;
        $port = $this->port;
        return $scheme.'://'.$host.($port is null ? '' : ':'.$port);
    }

    public function getPath(): string {
        return $this->path;
    }

    public function getQuery(): ?string {
        return $this->query;
    }

    public function getFragment(): ?string {
        return $this->fragment;
    }

    public function withScheme(?string $scheme): ParsedUri {
        return new ParsedUri(
            $scheme,
            $this->userInfo,
            $this->host,
            $this->port,
            $this->path,
            $this->query,
            $this->fragment,
        );
    }

    // The user info from a raw user and password; a null user removes it.
    public function withUserInfo(
        ?string $user,
        ?string $password = null,
    ): ParsedUri {
        $userInfo = $user is null
            ? null
            : Encoder::encodeUser($user).
            ($password is null ? '' : ':'.Encoder::encodePassword($password));
        return new ParsedUri(
            $this->scheme,
            $userInfo,
            $this->host,
            $this->port,
            $this->path,
            $this->query,
            $this->fragment,
        );
    }

    public function withHost(?string $host): ParsedUri {
        return new ParsedUri(
            $this->scheme,
            $this->userInfo,
            $host,
            $this->port,
            $this->path,
            $this->query,
            $this->fragment,
        );
    }

    public function withPort(?int $port): ParsedUri {
        return new ParsedUri(
            $this->scheme,
            $this->userInfo,
            $this->host,
            $port,
            $this->path,
            $this->query,
            $this->fragment,
        );
    }

    public function withPath(string $path): ParsedUri {
        return new ParsedUri(
            $this->scheme,
            $this->userInfo,
            $this->host,
            $this->port,
            $path,
            $this->query,
            $this->fragment,
        );
    }

    public function withQuery(?string $query): ParsedUri {
        return new ParsedUri(
            $this->scheme,
            $this->userInfo,
            $this->host,
            $this->port,
            $this->path,
            $query,
            $this->fragment,
        );
    }

    public function withFragment(?string $fragment): ParsedUri {
        return new ParsedUri(
            $this->scheme,
            $this->userInfo,
            $this->host,
            $this->port,
            $this->path,
            $this->query,
            $fragment,
        );
    }

    // The URI as RFC 3986 section 5.3 recomposes it.
    public function toString()[]: string {
        $scheme = $this->scheme;
        $authority = $this->getAuthority();
        $query = $this->query;
        $fragment = $this->fragment;
        return ($scheme is null ? '' : $scheme.':').
            ($authority is null ? '' : '//'.$authority).
            $this->path.
            ($query is null ? '' : '?'.$query).
            ($fragment is null ? '' : '#'.$fragment);
    }

    public function __toString(): string {
        return $this->toString();
    }
}
