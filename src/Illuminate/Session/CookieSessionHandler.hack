namespace Illuminate\Session;

use namespace HH\Lib\{C, Str};
use type Illuminate\Contracts\Encryption\{DecryptException, Encrypter};
use type HackCompat\Http\Cookie;
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Http\Request;
use type HackCompat\Session\RequestAwareSessionHandler;
use type Hacklar\Clock;

/**
 * Laravel's handler queues the payload on the request's CookieJar and
 * leaves encryption to the EncryptCookies middleware. The manager shares
 * one handler between concurrent requests here, so the handler encrypts
 * the payload itself and StartSession collects the queued cookies with
 * takeCookies. The payload cookie is named after the session ID with a
 * prefix, and its data is base64 encoded so binary session data survives
 * the JSON envelope.
 */
final class CookieSessionHandler implements RequestAwareSessionHandler {
    use \HackCompat\Session\SessionHandlerLifecycle;
    use \Illuminate\Support\InteractsWithTime;
    const string PREFIX = 'hacklar_session_';
    private Clock $clock;
    private dict<string, string> $incoming = dict[];
    private dict<string, ?string> $queued = dict[];

    public function __construct(
        private Encrypter $encrypter,
        protected int $minutes,
        protected bool $expireOnClose = false,
        ?Clock $clock = null,
    ) {
        $this->clock = $clock ?? new Clock();
    }

    public function forRequest(Request $request): this {
        $handler = clone $this;
        $handler->setRequest($request);
        return $handler;
    }

    public function setRequest(Request $request): void {
        $this->incoming = $request->cookies;
        $this->queued = dict[];
    }

    public static function isPayloadCookieName(string $name): bool {
        return Str\starts_with($name, self::PREFIX) &&
            Store::acceptsCookieId(Str\strip_prefix($name, self::PREFIX));
    }

    private static function cookieName(string $id): string {
        invariant(Store::acceptsCookieId($id), 'Invalid session cookie key');
        return self::PREFIX.$id;
    }

    private function readPayload(string $sessionId): string {
        $name = self::cookieName($sessionId);
        $payload = C\contains_key($this->queued, $name)
            ? $this->queued[$name]
            : ($this->incoming[$name] ?? null);
        if ($payload is null || $payload === '') return '';
        try {
            $value = $this->encrypter->decrypt(\rawurldecode($payload), false);
        } catch (DecryptException $_) {
            return '';
        }
        if (!($value is string)) return '';
        $envelope = CookieValuePrefix::validate(
            $name,
            $value,
            $this->encrypter->getAllKeys(),
        );
        if ($envelope is null) return '';
        $decoded = self::decodeJson($envelope);
        if (!($decoded is dict<_, _>)) return '';
        $expires = $decoded['expires'] ?? null;
        $data = $decoded['data'] ?? null;
        if (
            !($expires is int && $data is string) ||
            $this->currentTime() > $expires
        ) return '';
        $bytes = \base64_decode($data, true);
        return $bytes is string ? $bytes : '';
    }

    private static function decodeJson(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    public function validateId(string $id): bool {
        $name = self::PREFIX.$id;
        return C\contains_key($this->queued, $name)
            ? $this->queued[$name] is nonnull
            : C\contains_key($this->incoming, $name);
    }

    public async function read(string $sessionId): Awaitable<string> {
        return $this->readPayload($sessionId);
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $name = self::cookieName($sessionId);
        $encoded = \json_encode(dict[
            'data' => \base64_encode($data),
            'expires' => $this->availableAt($this->minutes * 60),
        ]) as string;
        $prefix = CookieValuePrefix::create($name, $this->encrypter->getKey());
        $this->queued[$name] =
            $this->encrypter->encrypt($prefix.$encoded, false);
        return true;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        $this->queued[self::cookieName($sessionId)] = null;
        return true;
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        return 0;
    }

    protected function currentTime(): int {
        return $this->clock->timestamp();
    }

    // The queued payload cookies, made by $make from the name, the value
    // (null for the ones to expire) and the Expires time: 0 for a browser
    // session cookie when the session expires on close, as Laravel queues
    // them.
    public function takeCookies(
        (function(string, ?string, int): Cookie) $make,
    ): vec<Cookie> {
        $cookies = vec[];
        $expires =
            $this->expireOnClose ? 0 : $this->availableAt($this->minutes * 60);
        foreach ($this->queued as $name => $payload) {
            $cookie = $make($name, $payload, $payload is null ? 1 : $expires);
            if (Str\length($cookie->__toString()) > 4096)
                throw new \LengthException(
                    'Session data exceeds the browser cookie size limit',
                );
            $cookies[] = $cookie;
        }
        foreach ($this->queued as $name => $payload) {
            if ($payload is null) unset($this->incoming[$name]);
            else $this->incoming[$name] = $payload;
        }
        $this->queued = dict[];
        return $cookies;
    }
}
