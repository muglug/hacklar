namespace HackCompat\Http;

use namespace HH\Lib\{C, Math, Regex, Str};

/**
 * The value Laravel's cookie APIs return in place of Symfony's
 * HttpFoundation Cookie, with Symfony's constructor and accessors.
 * __toString renders the Set-Cookie header line, encoding the name's
 * reserved characters as Symfony does, and validates the scope and HTTPS
 * rules for it. A null secure flag renders as Secure,
 * where Symfony falls back to the request's scheme.
 */
final class Cookie {
    const string SAMESITE_NONE = 'none';
    const string SAMESITE_LAX = 'lax';
    const string SAMESITE_STRICT = 'strict';

    private string $path;
    private ?string $sameSite;

    public function __construct(
        private string $name,
        private ?string $value = null,
        private int $expire = 0,
        ?string $path = '/',
        private ?string $domain = null,
        private ?bool $secure = null,
        private bool $httpOnly = true,
        private bool $raw = false,
        ?string $sameSite = self::SAMESITE_LAX,
        private bool $partitioned = false,
    ) {
        if ($name === '')
            throw new \InvalidArgumentException(
                'The cookie name cannot be empty.',
            );
        $this->path = $path is null || $path === '' ? '/' : $path;
        $sameSite = $sameSite is null || $sameSite === ''
            ? null
            : Str\lowercase($sameSite);
        if (
            $sameSite is nonnull &&
            $sameSite !== self::SAMESITE_LAX &&
            $sameSite !== self::SAMESITE_STRICT &&
            $sameSite !== self::SAMESITE_NONE
        )
            throw new \InvalidArgumentException(
                'The "sameSite" parameter value is not valid.',
            );
        $this->sameSite = $sameSite;
    }

    // Symfony's Cookie::fromString: the cookie a Set-Cookie line sets.
    public static function fromString(
        string $cookie,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $decode = false,
    ): Cookie {
        $parts = Str\split($cookie, ';');
        $pair = Str\split(Str\trim($parts[0]), '=', 2);
        $name = $decode ? \urldecode($pair[0]) : $pair[0];
        $value = $pair[1] ?? null;
        $attributes = dict[];
        foreach (\HH\Lib\Vec\drop($parts, 1) as $part) {
            $attribute = Str\split(Str\trim($part), '=', 2);
            if ($attribute[0] === '') continue;
            $attributes[Str\lowercase($attribute[0])] = $attribute[1] ?? '';
        }
        $expire = 0;
        $expires = $attributes['expires'] ?? null;
        if ($expires is nonnull) {
            $time = \strtotime($expires);
            if ($time is int) $expire = $time;
        }
        $maxAge = $attributes['max-age'] ?? null;
        if ($maxAge is nonnull && ((int)$maxAge > 0 || $expire > \time()))
            $expire = \time() + (int)$maxAge;
        return new Cookie(
            $name,
            $value is null ? null : \rawurldecode($value),
            $expire,
            $attributes['path'] ?? '/',
            $attributes['domain'] ?? null,
            C\contains_key($attributes, 'secure'),
            C\contains_key($attributes, 'httponly'),
            true,
            $attributes['samesite'] ?? null,
            C\contains_key($attributes, 'partitioned'),
        );
    }

    public function getName(): string {
        return $this->name;
    }

    public function getValue(): ?string {
        return $this->value;
    }

    public function getDomain(): ?string {
        return $this->domain;
    }

    public function getExpiresTime(): int {
        return $this->expire;
    }

    public function getMaxAge(): int {
        return Math\maxva(0, $this->expire - \time());
    }

    public function getPath(): string {
        return $this->path;
    }

    public function isSecure(): bool {
        return $this->secure ?? true;
    }

    public function isHttpOnly(): bool {
        return $this->httpOnly;
    }

    public function isRaw(): bool {
        return $this->raw;
    }

    public function isPartitioned(): bool {
        return $this->partitioned;
    }

    public function getSameSite(): ?string {
        return $this->sameSite;
    }

    // The Set-Cookie header line.
    public function __toString(): string {
        $name = $this->name;
        $value = $this->value ?? '';
        $path = $this->path;
        $domain = Str\lowercase($this->domain ?? '');
        $secure = $this->isSecure();
        $partitioned = $this->isPartitioned();
        $site = $this->sameSite;
        // Symfony encodes the reserved characters of a name that is not
        // raw (and rejects them in a raw one), so names such as
        // "encrypted[array_cookie]" are kept as given.
        if ($this->isRaw()) {
            invariant(
                !Regex\matches($name, re'/[=,; \t\r\n\x0B\x0C]/'),
                'Invalid cookie name',
            );
        } else {
            $name = Str\replace_every($name, dict[
                '=' => '%3D',
                ',' => '%2C',
                ';' => '%3B',
                ' ' => '%20',
                "\t" => '%09',
                "\r" => '%0D',
                "\n" => '%0A',
                "\x0B" => '%0B',
                "\x0C" => '%0C',
            ]);
        }
        invariant(
            !Regex\matches($name, re'/[\x00-\x1f\x7f]/'),
            'Invalid cookie name',
        );
        invariant(
            !$this->isRaw() ||
                Regex\matches(
                    $value,
                    re'/^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]*$/D',
                ),
            'Invalid raw cookie value',
        );
        invariant(
            Regex\matches($path, re'~^/[\x20-\x3a\x3c-\x7e]*$~D') &&
                (
                    $domain === '' ||
                    Regex\matches($domain, re'/^\.?[a-z0-9.-]+$/D')
                ),
            'Invalid cookie scope',
        );
        invariant(
            $secure ||
                (
                    $site !== self::SAMESITE_NONE &&
                    !$partitioned &&
                    !Str\starts_with($name, '__Host-') &&
                    !Str\starts_with($name, '__Secure-')
                ),
            'Cookie requires HTTPS',
        );
        invariant(
            !Str\starts_with($name, '__Host-') ||
                ($domain === '' && $path === '/'),
            'Invalid host cookie scope',
        );
        $line = $name.
            '='.
            ($this->isRaw() ? $value : \rawurlencode($value)).
            '; Path='.
            $path;
        if ($domain !== '') $line .= '; Domain='.$domain;
        if ($secure) $line .= '; Secure';
        if ($this->httpOnly) $line .= '; HttpOnly';
        if ($site is nonnull) $line .= '; SameSite='.Str\capitalize($site);
        if ($this->expire !== 0)
            $line .= '; Max-Age='.
                (string)$this->getMaxAge().
                '; Expires='.
                \gmdate('D, d M Y H:i:s', $this->expire).
                ' GMT';
        if ($partitioned) $line .= '; Partitioned';
        return $line;
    }
}
