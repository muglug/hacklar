namespace Illuminate\Http;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Http\Cookie;
use type Illuminate\Http\Exceptions\HttpResponseException;
use type Hacklar\HttpStatusText;

case type ResponseHeaderValues = string | vec<string>;

trait ResponseTrait {
    require class Response;

    public mixed $original = null;
    public ?\Throwable $exception = null;

    // Extra lines follow the primary header in the public dict. Use withoutHeader
    // to clear them before manually removing and recreating the same key.
    private dict<string, vec<string>> $additionalHeaders = dict[];

    public function status(): int {
        return $this->status;
    }

    public function statusText(): string {
        return HttpStatusText::forStatus($this->status) ?? 'unknown status';
    }

    public function content(): string {
        return $this->body;
    }

    public function getOriginalContent(): mixed {
        $original = $this->original;
        return
            $original is Response ? $original->getOriginalContent() : $original;
    }

    public function header(
        string $key,
        ResponseHeaderValues $values,
        bool $replace = true,
    ): this {
        $values = $values is string ? vec[$values] : $values;
        $normalized = Str\lowercase($key);
        if ($normalized === 'set-cookie') {
            if ($replace) $this->withoutHeader($key);
            foreach ($values as $line)
                $this->withCookieLine($line);
            return $this;
        }

        $name = $key;
        foreach ($this->headers as $stored => $_) {
            if (Str\lowercase($stored) === $normalized) {
                $name = $stored;
                break;
            }
        }
        if ($replace) $this->withoutHeader($key);
        if (C\is_empty($values)) return $this;

        if (C\contains_key($this->headers, $name)) {
            $this->additionalHeaders[$name] =
                Vec\concat($this->additionalHeaders[$name] ?? vec[], $values);
        } else {
            $this->headers[$name] = $values[0];
            $this->additionalHeaders[$name] = Vec\drop($values, 1);
        }
        return $this;
    }

    public function withHeaders(
        dict<string, ResponseHeaderValues> $headers,
    ): this {
        foreach ($headers as $key => $values)
            $this->header($key, $values);
        return $this;
    }

    // Hack-only: every value of a header, in order, as Laravel's
    // $response->headers->all($key) reads them (Set-Cookie excluded).
    public function headerValues(string $key): vec<string> {
        $normalized = Str\lowercase($key);
        foreach ($this->headers as $stored => $value) {
            if (Str\lowercase($stored) === $normalized)
                return Vec\concat(
                    vec[$value],
                    $this->additionalHeaders[$stored] ?? vec[],
                );
        }
        return vec[];
    }

    public function withoutHeader(ResponseHeaderValues $key): this {
        foreach ($key is string ? vec[$key] : $key as $name) {
            $normalized = Str\lowercase($name);
            foreach ($this->headers as $stored => $_) {
                if (Str\lowercase($stored) === $normalized)
                    unset($this->headers[$stored]);
            }
            foreach ($this->additionalHeaders as $stored => $_) {
                if (Str\lowercase($stored) === $normalized)
                    unset($this->additionalHeaders[$stored]);
            }
            if ($normalized === 'set-cookie') $this->additionalCookies = vec[];
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Public cookie additions support fluent responses. */
    public function cookie(Cookie $cookie): this {
        return $this->withCookie($cookie);
    }

    public function withCookie(Cookie $cookie): this {
        $this->withCookieLine($cookie->__toString());
        return $this;
    }

    public function withCookies(vec<Cookie> $cookies): this {
        foreach ($cookies as $cookie)
            $this->withCookie($cookie);
        return $this;
    }

    // Laravel builds the expired cookie with the cookie() helper and the
    // jar's defaults; there is no global jar here, so it uses Cookie's.
    /* HAKANA_IGNORE[UnusedReturnValue] Public cookie expiry supports fluent responses. */
    public function withoutCookie(
        string $cookie,
        ?string $path = null,
        ?string $domain = null,
    ): this {
        return $this->withCookie(
            new Cookie($cookie, null, \time() - 2628000 * 60, $path, $domain),
        );
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's signature scopes the expired cookies by path and domain. */
    public function withoutCookies(
        vec<string> $cookies,
        ?string $path = null,
        ?string $domain = null,
    ): this {
        foreach ($cookies as $cookie)
            $this->withoutCookie($cookie, $path, $domain);
        return $this;
    }

    // Adds a raw Set-Cookie line after any earlier ones.
    private function withCookieLine(string $cookie): void {
        $primary = null;
        foreach ($this->headers as $key => $value) {
            if (Str\lowercase($key) !== 'set-cookie') continue;
            $primary = $value;
            if ($key !== 'Set-Cookie') unset($this->headers[$key]);
        }
        $this->headers['Set-Cookie'] = $primary ?? $cookie;
        if ($primary is nonnull) $this->additionalCookies[] = $cookie;
    }

    public function withException(\Throwable $e): this {
        $this->exception = $e;
        return $this;
    }

    public function throwResponse(): noreturn {
        throw new HttpResponseException($this);
    }
}
