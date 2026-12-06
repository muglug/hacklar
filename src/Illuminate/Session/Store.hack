namespace Illuminate\Session;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom};
final class Store {
  const string COOKIE = '__Host-lara-data';
  private \Lara\SessionValues $flashes = dict[];
  private \Lara\SessionValues $openingFlash = dict[];
  private ?string $destroyed = null;
  private function __construct(
    private \Lara\SessionStore $store,
    private int $ttl,
    private string $token,
    private \Lara\SessionValues $visible,
  ) {}
  private static function token(): string {
    return \bin2hex(SecureRandom\string(32)) as string;
  }
  private static function id(string $token): string {
    return \hash('sha256', $token) as string;
  }
  private static function values(mixed $source): \Lara\SessionValues {
    $result = dict[];
    foreach (($source as dict<_, _>) as $key => $value)
      $result[(string)$key] = $value;
    return $result;
  }
  private static function decode(string $contents): mixed {
    return \HH\Lib\Str\starts_with($contents, '{')
      ? \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
      : \unserialize($contents);
  }
  private static function unpack(
    \Lara\SessionEntry $entry,
  ): \Lara\SessionState {
    $data = self::decode($entry['contents']) as dict<_, _>;
    return shape(
      'data' => self::values($data['data'] ?? dict[]),
      'flash' => self::values($data['flash'] ?? dict[]),
    );
  }
  private static function pack(\Lara\SessionState $state): \Lara\SessionEntry {
    return shape(
      'revision' => \bin2hex(SecureRandom\string(16)) as string,
      'contents' => \serialize($state),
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
        $state = self::unpack($entry);
        $session = new \Illuminate\Session\Store(
          $store,
          $ttl,
          $token,
          Dict\merge($state['data'], $state['flash']),
        );
        $session->openingFlash = $state['flash'];
      }
    }
    $session ??=
      new \Illuminate\Session\Store($store, $ttl, self::token(), dict[]);
    if (!($session->get('_token') is string)) $session->regenerateToken();
    return $session;
  }
  public function get(string $key): mixed {
    return $this->visible[$key] ?? null;
  }
  public function put(string $key, mixed $value): void {
    $this->visible[$key] = $value;
  }
  public function forget(string $key): void {
    unset($this->visible[$key]);
    unset($this->flashes[$key]);
    unset($this->openingFlash[$key]);
  }
  public function flash(string $key, mixed $value): void {
    $this->flashes[$key] = $value;
    $this->visible[$key] = $value;
    unset($this->openingFlash[$key]);
  }
  public function reflash(): void {
    $this->flashes = Dict\merge($this->openingFlash, $this->flashes);
    $this->openingFlash = dict[];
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
    $this->visible = dict[];
    $this->flashes = dict[];
    $this->openingFlash = dict[];
    $this->destroyed = self::id($this->token);
    $this->token = self::token();
  }
  public async function save(
    \Illuminate\Http\Response $response,
  ): Awaitable<void> {
    if (
      $response->status === 409 &&
      ($response->headers['X-Inertia-Location'] ?? null) is nonnull
    ) $this->reflash();
    $data = $this->visible;
    foreach ($this->openingFlash as $key => $_)
      unset($data[$key]);
    foreach ($this->flashes as $key => $_)
      unset($data[$key]);
    if ($this->destroyed is nonnull)
      await $this->store->destroy($this->destroyed);
    await $this->store->write(
      self::id($this->token),
      self::pack(shape('data' => $data, 'flash' => $this->flashes)),
      $this->ttl,
    );
    $response->cookie(
      self::COOKIE.'='.$this->token.'; Path=/; Secure; HttpOnly; SameSite=Lax',
    );
    $response->headers['Cache-Control'] = 'private, no-store';
  }
}
