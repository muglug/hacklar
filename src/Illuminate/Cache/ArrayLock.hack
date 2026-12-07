namespace Illuminate\Cache;

final class ArrayLock extends Lock {
    public function __construct(
        protected ArrayStore $store,
        string $name,
        int $seconds,
        ?string $owner = null,
    ) {
        parent::__construct($name, $seconds, $owner);
    }

    public async function acquire(): Awaitable<bool> {
        $now = $this->store->preciseTime();
        $expiration = $this->store->locks[$this->name]['expiresAt'] ?? null;
        if ($this->exists() && ($expiration is null || $expiration > $now))
            return false;
        $this->store->locks[$this->name] = shape(
            'owner' => $this->owner,
            'expiresAt' =>
                $this->seconds === 0 ? null : $now + (float)$this->seconds,
        );
        return true;
    }

    protected function exists(): bool {
        return \HH\Lib\C\contains_key($this->store->locks, $this->name);
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */

    <<__Override>>
    public async function refresh(?int $seconds = null): Awaitable<bool> {
        if (!await $this->isOwnedByCurrentProcess()) return false;
        $now = $this->store->preciseTime();
        $expiresAt = $this->store->locks[$this->name]['expiresAt'];
        if ($expiresAt is nonnull && $expiresAt <= $now) return false;
        $seconds ??= $this->seconds;
        $this->store->locks[$this->name]['expiresAt'] =
            $seconds === 0 ? null : $now + (float)$seconds;
        return true;
    }

    public async function release(): Awaitable<bool> {
        if (!$this->exists()) return false;
        if (!await $this->isOwnedByCurrentProcess()) return false;
        await $this->forceRelease();
        return true;
    }

    protected async function getCurrentOwner(): Awaitable<?string> {
        if (!$this->exists()) return null;
        return $this->store->locks[$this->name]['owner'];
    }

    public async function forceRelease(): Awaitable<void> {
        unset($this->store->locks[$this->name]);
    }
}
