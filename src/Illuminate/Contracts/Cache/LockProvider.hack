namespace Illuminate\Contracts\Cache;

interface LockProvider {
    // A lock on $name held for $seconds once acquired; 0 never expires.
    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): \Illuminate\Cache\Lock;

    // The lock another process acquired as $owner.
    public function restoreLock(
        string $name,
        string $owner,
    ): \Illuminate\Cache\Lock;
}
