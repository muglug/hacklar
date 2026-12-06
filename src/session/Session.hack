namespace Lara;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom};

type SessionValues = dict<string, mixed>;
type SessionState = shape('data' => SessionValues, 'flash' => SessionValues);

final class Session {
  const string COOKIE = '__Host-lara-data';
  private SessionValues $writes = dict[];
  private SessionValues $flashes = dict[];
  private keyset<string> $removals = keyset[];
  private SessionValues $openingFlash = dict[];
  private bool $rotating = false;
  private bool $clearing = false;
  private function __construct(
    private SessionStore $store,
    private int $ttl,
    private string $token,
    private bool $existing,
    private SessionValues $visible,
  ) {}
  private static function token(): string {
    return \bin2hex(SecureRandom\string(32)) as string;
  }
  private static function id(string $token): string {
    return \hash('sha256', $token) as string;
  }
  private static function values(mixed $source): SessionValues {
    $result = dict[];
    foreach (($source as dict<_, _>) as $key => $value)
      $result[(string)$key] = $value;
    return $result;
  }
  private static function unpack(SessionEntry $entry): SessionState {
    $decoded = self::decode($entry['contents']);
    return shape(
      'data' => self::values($decoded['data'] ?? null),
      'flash' => self::values($decoded['flash'] ?? null),
    );
  }
  private static function decode(string $contents): dict<arraykey, mixed> {
    return \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
      as dict<_, _>;
  }
  private static function pack(SessionState $state): SessionEntry {
    $encoded = \json_encode($state);
    invariant($encoded is string, 'Session values must be JSON encodable');
    return shape(
      'revision' => \bin2hex(SecureRandom\string(16)) as string,
      'contents' => $encoded,
    );
  }
  public static async function open(
    SessionStore $store,
    int $ttl,
    Request $request,
  ): Awaitable<Session> {
    invariant($ttl > 0, 'Session TTL must be positive');
    $token = $request->cookies[self::COOKIE] ?? '';
    if (Regex\matches($token, re'/^[a-f0-9]{64}$/D')) {
      $id = self::id($token);
      for ($i = 0; $i < 16; $i++) {
        $entry = await $store->read($id);
        if ($entry is null) break;
        $state = self::unpack($entry);
        $visible = Dict\merge($state['data'], $state['flash']);
        $openingFlash = $state['flash'];
        if (!C\is_empty($openingFlash)) {
          $state['flash'] = dict[];
          if (
            !await $store->replace(
              $id,
              $entry['revision'],
              $id,
              self::pack($state),
              $ttl,
            )
          ) continue;
        }
        $session = new Session($store, $ttl, $token, true, $visible);
        $session->openingFlash = $openingFlash;
        return $session;
      }
      if ($i === 16) throw new HttpError(409, 'Concurrent session update');
    }
    return new Session($store, $ttl, self::token(), false, dict[]);
  }
  public function get(string $key): mixed {
    return $this->visible[$key] ?? null;
  }
  public function put(string $key, mixed $value): void {
    $this->writes[$key] = $value;
    $this->visible[$key] = $value;
    unset($this->removals[$key]);
    unset($this->flashes[$key]);
  }
  public function forget(string $key): void {
    $this->removals[] = $key;
    unset($this->visible[$key]);
    unset($this->writes[$key]);
    unset($this->flashes[$key]);
  }
  public function flash(string $key, mixed $value): void {
    $this->flashes[$key] = $value;
    $this->visible[$key] = $value;
  }
  public function regenerate(): void {
    $this->rotating = true;
  }
  public function invalidate(): void {
    $this->clearing = true;
    $this->rotating = true;
    $this->visible = dict[];
    $this->writes = dict[];
    $this->flashes = dict[];
    $this->removals = keyset[];
  }
  public async function save(Response $response): Awaitable<void> {
    $changed = $this->rotating ||
      !C\is_empty($this->writes) ||
      !C\is_empty($this->removals) ||
      !C\is_empty($this->flashes);
    if (!$this->existing && !$changed) return;
    $id = self::id($this->token);
    $next = $this->rotating ? self::token() : $this->token;
    for ($attempt = 0; $attempt < 16; $attempt++) {
      $entry = null;
      if ($this->existing) {
        $entry = await $this->store->read($id);
        if ($entry is null) {
          if (!$changed) return;
          throw new HttpError(409, 'Session expired or rotated');
        }
      }
      $state = $entry is null || $this->clearing
        ? shape('data' => dict[], 'flash' => dict[])
        : self::unpack($entry);
      foreach ($this->removals as $key) {
        unset($state['data'][$key]);
        unset($state['flash'][$key]);
      }
      foreach ($this->writes as $key => $value) {
        $state['data'][$key] = $value;
        unset($state['flash'][$key]);
      }
      if (
        !$this->clearing &&
        $response->status === 409 &&
        ($response->headers['X-Inertia-Location'] ?? null) is nonnull
      )
        $state['flash'] = Dict\merge($this->openingFlash, $state['flash']);
      $state['flash'] = Dict\merge($state['flash'], $this->flashes);
      if (
        !await $this->store->replace(
          $id,
          $entry['revision'] ?? null,
          self::id($next),
          self::pack($state),
          $this->ttl,
        )
      ) continue;
      if (!$this->existing || $this->rotating)
        $response->cookie(
          self::COOKIE.'='.$next.'; Path=/; Secure; HttpOnly; SameSite=Lax',
        );
      $response->headers['Cache-Control'] = 'private, no-store';
      return;
    }
    throw new HttpError(409, 'Concurrent session update');
  }
}

final class Sessions {
  public function __construct(private SessionStore $store, private int $ttl) {}
  public async function handle(
    Request $request,
    Handler $next,
  ): Awaitable<Response> {
    $session = await Session::open($this->store, $this->ttl, $request);
    $request->session = $session;
    $response = await $next($request);
    await $session->save($response);
    return $response;
  }
}
