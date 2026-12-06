namespace Lara;

// Owned by a request or CLI operation. Keys coalesce duplicate refreshes.
final class Deferred {
  private dict<arraykey, (function(): Awaitable<void>)> $work = dict[];
  public function push((function(): Awaitable<void>) $work): void {
    $this->work[\HH\Lib\C\count($this->work)] = $work;
  }
  public function once(
    string $name,
    (function(): Awaitable<void>) $work,
  ): void {
    if (!\HH\Lib\C\contains_key($this->work, $name)) $this->work[$name] = $work;
  }
  public async function run(): Awaitable<void> {
    $pending = $this->work;
    $this->work = dict[];
    foreach ($pending as $work) {
      try {
        await $work();
      } catch (\Throwable $error) {
        \error_log('Deferred callback failed: '.\get_class($error));
      }
    }
  }
}

final class FlexibleCache {
  public function __construct(
    private CacheStore $cache,
    private LockBackend $locks,
  ) {}
  public async function remember(
    string $key,
    int $fresh,
    int $lifetime,
    Deferred $defer,
    (function(): Awaitable<string>) $load,
  ): Awaitable<string> {
    invariant(
      $fresh >= 0 && $lifetime > $fresh,
      'Invalid fresh and stale intervals',
    );
    $id = 'flexible:'.(\hash('sha256', $key) as string);
    $entry = await $this->cache->get($id);
    $refresh = async () ==> {
      $value = await $load();
      await $this->cache->put(
        $id,
        (string)\time().':'.\bin2hex(\HH\Lib\SecureRandom\string(8)).':'.$value,
        $lifetime,
      );
      return $value;
    };
    if ($entry is null) return await $refresh();
    $parts = \HH\Lib\Str\split($entry, ':', 3);
    if (Value::integer($parts[0]) + $fresh <= \time()) {
      $defer->once($id, async () ==> {
        $lock = await CacheLock::acquire($this->locks, $id, 60);
        if ($lock is null) return;
        try {
          if ((await $this->cache->get($id)) === $entry) await $refresh();
        } finally {
          await $lock->release();
        }
      });
    }
    return $parts[2];
  }
}
