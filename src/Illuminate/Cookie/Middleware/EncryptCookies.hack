namespace Illuminate\Cookie\Middleware;

use namespace HH\Lib\{C, Keyset, Str};
use type Illuminate\Contracts\Encryption\{DecryptException, Encrypter};
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Foundation\Http\Middleware\PreventRequestForgery;
use type Illuminate\Http\{Request, Response};

case type CookieNames = string | vec<string> | keyset<string>;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend the Laravel cookie middleware. */
class EncryptCookies {
    protected static keyset<string> $neverEncrypt = keyset[];
    protected static bool $serialize = false;

    public function __construct(
        protected Encrypter $encrypter,
        protected keyset<string> $except = keyset[],
        private ?(function(string): bool) $exceptWhen = null,
    ) {}

    public function disableFor(CookieNames $name): void {
        $this->except =
            Keyset\union($this->except, $name is string ? vec[$name] : $name);
    }

    public async function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<Response> {
        return $this->encrypt(await $next($this->decrypt($request)));
    }

    protected function decrypt(Request $request): Request {
        foreach ($request->cookies as $name => $cookie) {
            if ($this->isDisabled($name)) continue;
            $value = $this->decryptValue($name, $cookie);
            if ($value is nonnull) $request->cookies[$name] = $value;
            else unset($request->cookies[$name]);
        }
        $token = $request->headers['x-xsrf-token'] ?? null;
        if (
            $token is nonnull &&
            !$this->isDisabled(PreventRequestForgery::COOKIE)
        ) {
            $value = $this->decryptValue(PreventRequestForgery::COOKIE, $token);
            if ($value is nonnull) $request->headers['x-xsrf-token'] = $value;
            else unset($request->headers['x-xsrf-token']);
        }
        return $request;
    }

    private function decryptValue(string $name, string $cookie): ?string {
        try {
            $value = $this->decryptCookie($name, $cookie);
            return
                $value is string ? $this->validateValue($name, $value) : null;
        } catch (DecryptException $_) {
            return null;
        }
    }

    protected function validateValue(string $key, string $value): ?string {
        return CookieValuePrefix::validate(
            $key,
            $value,
            $this->encrypter->getAllKeys(),
        );
    }

    // Validates each value of an array cookie, which PHP names key[index].
    protected function validateArray(
        string $key,
        dict<arraykey, string> $value,
    ): dict<arraykey, ?string> {
        $validated = dict[];
        foreach ($value as $index => $subValue)
            $validated[$index] =
                $this->validateValue($key.'['.(string)$index.']', $subValue);
        return $validated;
    }

    protected function decryptArray(
        dict<string, string> $cookie,
    ): dict<string, mixed> {
        $decrypted = dict[];
        foreach ($cookie as $key => $value)
            $decrypted[$key] =
                $this->encrypter->decrypt($value, static::serialized($key));
        return $decrypted;
    }

    protected function decryptCookie(string $name, string $cookie): mixed {
        return $this->encrypter
            ->decrypt(\rawurldecode($cookie), static::serialized($name));
    }

    protected function encrypt(Response $response): Response {
        foreach ($response->headers as $key => $line)
            if (Str\lowercase($key) === 'set-cookie')
                $response->headers[$key] = $this->encryptCookie($line);
        foreach ($response->additionalCookies as $i => $line)
            $response->additionalCookies[$i] = $this->encryptCookie($line);
        return $response;
    }

    private function encryptCookie(string $line): string {
        $parts = Str\split($line, ';', 2);
        $pair = Str\split($parts[0], '=', 2);
        invariant(C\count($pair) === 2, 'Malformed Set-Cookie header');
        $name = $pair[0];
        if ($this->isDisabled($name)) return $line;
        $value = $this->encrypter->encrypt(
            CookieValuePrefix::create($name, $this->encrypter->getKey()).
            \rawurldecode($pair[1]),
            static::serialized($name),
        );
        return $this->duplicate($line, $value);
    }

    // The Set-Cookie line with its value replaced and attributes kept.
    protected function duplicate(string $cookie, string $value): string {
        $parts = Str\split($cookie, ';', 2);
        $name = Str\split($parts[0], '=', 2)[0];
        $attributes = isset($parts[1]) ? ';'.$parts[1] : '';
        return $name.'='.\rawurlencode($value).$attributes;
    }

    public function isDisabled(string $name): bool {
        $condition = $this->exceptWhen;
        return C\contains($this->except, $name) ||
            C\contains(static::$neverEncrypt, $name) ||
            ($condition is nonnull && $condition($name));
    }

    public static function except(CookieNames $cookies): void {
        static::$neverEncrypt = Keyset\union(
            static::$neverEncrypt,
            $cookies is string ? vec[$cookies] : $cookies,
        );
    }

    public static function serialized(string $_name): bool {
        return static::$serialize;
    }

    public static function flushState(): void {
        static::$neverEncrypt = keyset[];
        static::$serialize = false;
    }
}
