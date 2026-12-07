namespace Illuminate\Session;

use namespace HH\Lib\{C, Str};
use type Illuminate\Contracts\Encryption\{DecryptException, Encrypter};
use type Illuminate\Cookie\{CookieJar, CookieValuePrefix};
use type Illuminate\Http\Request;
use type Hacklar\{
    Clock,
    CookieOptions,
    RequestAwareSessionStore,
    SessionEntry,
    SessionGarbageCollector,
};

final class CookieSessionHandler
    implements RequestAwareSessionStore, SessionGarbageCollector {
    use \HackCompat\Session\SessionHandlerLifecycle;
    use \Illuminate\Support\InteractsWithTime;
    const string PREFIX = 'hacklar_session_';
    private Clock $clock;
    private dict<string, string> $incoming = dict[];
    private dict<string, ?string> $queued = dict[];

    public function __construct(
        private Encrypter $encrypter,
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

    private function readEntry(string $id): ?SessionEntry {
        $name = self::cookieName($id);
        $payload = C\contains_key($this->queued, $name)
            ? $this->queued[$name]
            : ($this->incoming[$name] ?? null);
        if ($payload is null || $payload === '') return null;
        try {
            $value = $this->encrypter->decrypt(\rawurldecode($payload), false);
        } catch (DecryptException $_) {
            return null;
        }
        if (!($value is string)) return null;
        $envelope = CookieValuePrefix::validate(
            $name,
            $value,
            $this->encrypter->getAllKeys(),
        );
        if ($envelope is null) return null;
        return $this->decodeEntry(
            \json_decode($envelope, true, 512, \JSON_FB_HACK_ARRAYS),
        );
    }

    private function decodeEntry(mixed $data): ?SessionEntry {
        if (!($data is dict<_, _>)) return null;
        $expires = $data['expires'] ?? null;
        $revision = $data['revision'] ?? null;
        $contents = $data['data'] ?? null;
        if (
            !($expires is int && $revision is string && $contents is string) ||
            $expires < $this->clock->timestamp()
        ) return null;
        $decoded = \base64_decode($contents, true);
        $version = \base64_decode($revision, true);
        return $decoded is string && $version is string
            ? shape('revision' => $version, 'contents' => $decoded)
            : null;
    }

    public function validateId(string $id): bool {
        return $this->readEntry($id) is nonnull;
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        return $this->readEntry($sessionId);
    }

    public async function write(
        string $id,
        SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        $now = $this->clock->timestamp();
        invariant(
            $ttl > 0 && $now <= \PHP_INT_MAX - $ttl,
            'Invalid session cookie lifetime',
        );
        $name = self::cookieName($id);
        $encoded = \json_encode(dict[
            'data' => \base64_encode($entry['contents']),
            'expires' => $now + $ttl,
            'revision' => \base64_encode($entry['revision']),
        ]) as string;
        $prefix = CookieValuePrefix::create($name, $this->encrypter->getKey());
        $this->queued[$name] =
            $this->encrypter->encrypt($prefix.$encoded, false);
    }

    public async function destroy(string $sessionId): Awaitable<void> {
        $this->queued[self::cookieName($sessionId)] = null;
    }

    public function gc(int $_lifetime): int {
        return 0;
    }

    public function takeCookies(CookieOptions $options): vec<string> {
        $cookies = vec[];
        foreach ($this->queued as $name => $payload) {
            $attributes = $options;
            if ($payload is null) {
                $attributes['max_age'] = 0;
                $attributes['expires'] = 1;
            }
            $header = CookieJar::make($name, $payload ?? '', $attributes);
            if (Str\length($header) > 4096)
                throw new \LengthException(
                    'Session data exceeds the browser cookie size limit',
                );
            $cookies[] = $header;
        }
        foreach ($this->queued as $name => $payload) {
            if ($payload is null) unset($this->incoming[$name]);
            else $this->incoming[$name] = $payload;
        }
        $this->queued = dict[];
        return $cookies;
    }
}
