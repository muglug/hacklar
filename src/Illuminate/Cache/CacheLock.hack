namespace Illuminate\Cache;

use type Illuminate\Contracts\Cache\Store;

// A lock kept as an ordinary cache item, for stores without their own.
<<__Sealed(FileLock::class)>>
class CacheLock extends Lock {
    public function __construct(
        protected Store $store,
        string $name,
        int $seconds,
        ?string $owner = null,
    ) {
        parent::__construct($name, $seconds, $owner);
    }

    public async function acquire(): Awaitable<bool> {
        $store = $this->store;
        if ($store is \HackCompat\Cache\AddsItems && $this->seconds > 0)
            return await $store->add($this->name, $this->owner, $this->seconds);
        if ((await $store->get($this->name)) is nonnull) return false;
        if ($this->seconds > 0)
            return await $store->put($this->name, $this->owner, $this->seconds);
        return await $store->forever($this->name, $this->owner);
    }

    public async function release(): Awaitable<bool> {
        if (await $this->isOwnedByCurrentProcess())
            return await $this->store->forget($this->name);
        return false;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function forceRelease(): Awaitable<void> {
        await $this->store->forget($this->name);
    }

    protected async function getCurrentOwner(): Awaitable<?string> {
        $owner = await $this->store->get($this->name);
        return $owner is string ? $owner : null;
    }
}
