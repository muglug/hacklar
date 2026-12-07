namespace Illuminate\Cache;

final class NoLock extends Lock {
    public async function acquire(): Awaitable<bool> {
        return true;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */

    <<__Override>>
    public async function refresh(?int $_seconds = null): Awaitable<bool> {
        return true;
    }

    public async function release(): Awaitable<bool> {
        return true;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function forceRelease(): Awaitable<void> {}

    <<__Override>>
    public async function isLocked(): Awaitable<bool> {
        return false;
    }

    protected async function getCurrentOwner(): Awaitable<?string> {
        return $this->owner;
    }
}
