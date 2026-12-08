namespace Illuminate\Console;

use type Illuminate\Contracts\Cache\{Factory as Cache, LockProvider, Store};

/**
 * Laravel's cache-backed command isolation mutex. A store with locks
 * holds a lock named after the command for an hour; any other store
 * keeps a cache entry. Laravel duck-types isolatableId() and
 * isolationLockExpiresAt() on the command; here the command names them
 * (Command::isolatableId() and isolationLockExpiresAt()). DynamoDB is
 * not ported, so every lock provider uses locks.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's mutex is extensible. */
class CacheCommandMutex implements CommandMutex {
    use \Illuminate\Support\InteractsWithTime;

    // The cache store that should be used.
    public ?string $store = null;

    // Create a new command mutex.
    public function __construct(public Cache $cache) {}

    // Attempt to obtain a command mutex for the given command.
    public function create(Command $command): Awaitable<bool> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();
        $expiresAt = $command->isolationLockExpiresAt();

        if ($store is LockProvider && $this->shouldUseLocks($store))
            return $store->lock($this->commandMutexName($command), $expiresAt)
                ->acquire();

        return $repository->add(
            $this->commandMutexName($command),
            true,
            $expiresAt,
        );
    }

    // Determine if a command mutex exists for the given command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function exists(Command $command): Awaitable<bool> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();

        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            $lock = $store->lock($this->commandMutexName($command));
            $exists = !await $lock->acquire();
            if (!$exists) await $lock->release();
            return $exists;
        }

        return await $repository->has($this->commandMutexName($command));
    }

    // Release the mutex for the given command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function forget(Command $command): Awaitable<bool> {
        $repository = $this->cache->store($this->store);
        $store = $repository->getStore();

        if ($store is LockProvider && $this->shouldUseLocks($store)) {
            await $store->lock($this->commandMutexName($command))
                ->forceRelease();
            return true;
        }

        return await $repository->forget($this->commandMutexName($command));
    }

    // Get the isolatable command mutex name.
    protected function commandMutexName(Command $command): string {
        $baseName =
            'framework'.\DIRECTORY_SEPARATOR.'command-'.$command->getName();
        $id = $command->isolatableId();

        return $id is null ? $baseName : $baseName.'-'.$id;
    }

    // Specify the cache store that should be used.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function useStore(?string $store): this {
        $this->store = $store;
        return $this;
    }

    // Determine if the given store should use locks for command mutexes.
    protected function shouldUseLocks(Store $store): bool {
        return $store is LockProvider;
    }
}
