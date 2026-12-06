namespace Illuminate\Session;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
case type SessionKeys = string | vec<string>;

final class Store {
  const string COOKIE = '__Host-lara-data';
  private ?string $destroyed = null;
  private function __construct(
    private \Lara\SessionStore $store,
    private int $ttl,
    private string $token,
    private \Lara\SessionValues $attributes,
  ) {}
  private static function token(): string {
    return \bin2hex(SecureRandom\string(32)) as string;
  }
  private static function id(string $token): string {
    return \hash('sha256', $token) as string;
  }
  private static function values(mixed $source): \Lara\SessionValues {
    $result = dict[];
    if ($source is dict<_, _> || $source is vec<_>) {
      foreach ($source as $key => $value)
        $result[(string)$key] = $value;
    }
    return $result;
  }
  private static function decode(string $contents): mixed {
    return Str\starts_with($contents, '{')
      ? \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
      : \unserialize($contents);
  }
  private static function pack(
    \Lara\SessionValues $attributes,
  ): \Lara\SessionEntry {
    return shape(
      'revision' => \bin2hex(SecureRandom\string(16)) as string,
      'contents' => \serialize($attributes),
    );
  }
  public static async function open(
    \Lara\SessionStore $store,
    int $ttl,
    \Illuminate\Http\Request $request,
  ): Awaitable<\Illuminate\Session\Store> {
    invariant($ttl > 0, 'Session TTL must be positive');
    $token = $request->cookies[self::COOKIE] ?? '';
    $session = null;
    if (Regex\matches($token, re'/^[a-f0-9]{64}$/D')) {
      $entry = await $store->read(self::id($token));
      if ($entry is nonnull) {
        $attributes = self::values(self::decode($entry['contents']));
        $session =
          new \Illuminate\Session\Store($store, $ttl, $token, $attributes);
        $session->restoreLegacyFlash($attributes);
      }
    }
    $session ??=
      new \Illuminate\Session\Store($store, $ttl, self::token(), dict[]);
    if (!($session->get('_token') is string)) $session->regenerateToken();
    return $session;
  }

  private function restoreLegacyFlash(\Lara\SessionValues $stored): void {
    // Earlier sessions stored an envelope containing exactly data and flash.
    $data = $stored['data'] ?? null;
    $flash = $stored['flash'] ?? null;
    if (
      C\count($stored) !== 2 ||
      !($data is dict<_, _> || $data is vec<_>) ||
      !($flash is dict<_, _> || $flash is vec<_>)
    ) return;
    $this->attributes = self::values($data);
    $old = vec[];
    foreach (self::values($flash) as $key => $value) {
      $this->put($key, $value);
      $old[] = $key;
    }
    $this->put('_flash.old', $old);
  }

  public function get(string $key, mixed $default = null): mixed {
    return self::read($this->attributes, $key, $default);
  }
  private static function read(
    mixed $values,
    string $key,
    mixed $default,
  ): mixed {
    if ($values is dict<_, _> && C\contains_key($values, $key))
      return $values[$key];
    $node = $values;
    foreach (Str\split($key, '.') as $part) {
      if ($node is dict<_, _> && C\contains_key($node, $part)) {
        $node = $node[$part];
      } else if (
        ($node is vec<_> || $node is dict<_, _>) &&
        (string)(int)$part === $part &&
        C\contains_key($node, (int)$part)
      ) {
        $node = $node[(int)$part];
      } else {
        if (!($default is \Closure)) return $default;
        /* HH_FIXME[4009] A runtime Closure is callable; Hack cannot recover its erased signature. */
        return $default();
      }
    }
    return $node;
  }
  public function put(string $key, mixed $value): void {
    $parts = Str\split($key, '.', 2);
    $tail = $parts[1] ?? null;
    $this->attributes[$parts[0]] = $tail is null
      ? $value
      : self::write($this->attributes[$parts[0]] ?? null, $tail, $value);
  }
  private static function write(
    mixed $values,
    string $key,
    mixed $value,
  ): dict<arraykey, mixed> {
    $result =
      $values is dict<_, _> || $values is vec<_> ? dict($values) : dict[];
    $parts = Str\split($key, '.', 2);
    $head = (string)(int)$parts[0] === $parts[0] ? (int)$parts[0] : $parts[0];
    $tail = $parts[1] ?? null;
    $result[$head] = $tail is null
      ? $value
      : self::write($result[$head] ?? null, $tail, $value);
    return $result;
  }
  public function forget(SessionKeys $keys): void {
    foreach ($keys is string ? vec[$keys] : $keys as $key) {
      if (C\contains_key($this->attributes, $key)) {
        unset($this->attributes[$key]);
        continue;
      }
      $parts = Str\split($key, '.', 2);
      $head = $parts[0];
      $tail = $parts[1] ?? null;
      if ($tail is nonnull && C\contains_key($this->attributes, $head))
        $this->attributes[$head] =
          self::removeNestedKey($this->attributes[$head], $tail);
    }
  }
  private static function removeNestedKey(mixed $node, string $key): mixed {
    if (!($node is dict<_, _> || $node is vec<_>)) return $node;
    $parts = Str\split($key, '.', 2);
    $part = $parts[0];
    $index = (int)$part;
    $head = $node is dict<_, _> && C\contains_key($node, $part)
      ? $part
      : ((string)$index === $part ? $index : $part);
    if (!C\contains_key($node, $head)) return $node;
    $tail = $parts[1] ?? null;
    if ($tail is null) {
      $remaining = dict($node);
      unset($remaining[$head]);
      return $remaining;
    }
    if ($node is vec<_>) {
      $position = $head as int;
      $node[$position] = self::removeNestedKey($node[$position], $tail);
    } else {
      $node[$head] = self::removeNestedKey($node[$head], $tail);
    }
    return $node;
  }
  /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel pull accepts a fallback for missing values. */
  public function pull(string $key, mixed $default = null): mixed {
    $value = $this->get($key, $default);
    $this->forget($key);
    return $value;
  }
  public function flash(string $key, mixed $value = true): void {
    $this->put($key, $value);
    $new = $this->flashKeys('_flash.new');
    $new[] = $key;
    $this->put('_flash.new', $new);
    $this->removeFromOldFlashData(vec[$key]);
  }

  public function now(string $key, mixed $value): void {
    $this->put($key, $value);
    $old = $this->flashKeys('_flash.old');
    $old[] = $key;
    $this->put('_flash.old', $old);
  }

  public function keep(?SessionKeys $keys = null, string ...$more): void {
    $selected = $keys is vec<_>
      ? $keys
      : Vec\concat($keys is null ? vec[] : vec[$keys], $more);
    $this->mergeNewFlashes($selected);
    $this->removeFromOldFlashData($selected);
  }

  public function reflash(): void {
    $this->mergeNewFlashes($this->flashKeys('_flash.old'));
    $this->put('_flash.old', vec[]);
  }

  private function flashKeys(string $key): vec<string> {
    $value = $this->get($key);
    if (!($value is vec<_> || $value is dict<_, _>)) return vec[];
    $keys = vec[];
    foreach ($value as $item)
      if ($item is string) $keys[] = $item;
    return $keys;
  }

  protected function mergeNewFlashes(vec<string> $keys): void {
    $new = keyset($this->flashKeys('_flash.new'));
    foreach ($keys as $key)
      $new[] = $key;
    $this->put('_flash.new', vec($new));
  }

  protected function removeFromOldFlashData(vec<string> $keys): void {
    $removed = keyset($keys);
    $old = Vec\filter(
      $this->flashKeys('_flash.old'),
      $key ==> !C\contains($removed, $key),
    );
    $this->put('_flash.old', $old);
  }

  public function ageFlashData(): void {
    $this->forget($this->flashKeys('_flash.old'));
    $this->put('_flash.old', $this->flashKeys('_flash.new'));
    $this->put('_flash.new', vec[]);
  }
  public function regenerateToken(): void {
    $this->put('_token', self::token());
  }
  /* HAKANA_IGNORE[UnusedOptionalParameter] Callers may destroy the previous session. */
  public function regenerate(bool $destroy = false): void {
    if ($destroy) $this->destroyed = self::id($this->token);
    $this->token = self::token();
    $this->regenerateToken();
  }
  public function invalidate(): void {
    $this->attributes = dict[];
    $this->destroyed = self::id($this->token);
    $this->token = self::token();
  }
  public async function save(
    \Illuminate\Http\Response $response,
  ): Awaitable<void> {
    $saved = clone $this;
    if (
      $response->status === 409 &&
      ($response->headers['X-Inertia-Location'] ?? null) is nonnull
    ) $saved->reflash();
    $saved->ageFlashData();
    if ($this->destroyed is nonnull)
      await $this->store->destroy($this->destroyed);
    await $this->store->write(
      self::id($this->token),
      self::pack($saved->attributes),
      $this->ttl,
    );
    $this->attributes = $saved->attributes;
    $response->cookie(
      self::COOKIE.'='.$this->token.'; Path=/; Secure; HttpOnly; SameSite=Lax',
    );
    $response->headers['Cache-Control'] = 'private, no-store';
  }
}
