namespace Illuminate\Cache;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};
use type Illuminate\Contracts\Filesystem\LockTimeoutException;
use type Illuminate\Filesystem\{Filesystem, LockableFile};

type FileStorePayload = shape('data' => mixed, 'time' => ?int);

/**
 * Laravel's file store: each item is a file named by the SHA-1 of its key,
 * holding a ten-digit expiry timestamp followed by the serialized value.
 * A frozen Hacklar\Clock stands in for Carbon's test clock.
 */
final class FileStore
    implements \HackCompat\Cache\AddsItems, CanFlushLocks, LockProvider {
    use \Illuminate\Support\InteractsWithTime;
    use RetrievesMultipleKeys;

    protected ?string $lockDirectory = null;

    public function __construct(
        protected Filesystem $files,
        protected string $directory,
        protected ?int $filePermission = null,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public async function get(string $key): Awaitable<mixed> {
        return (await $this->getPayload($key))['data'];
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $path = $this->path($key);
        $this->ensureCacheDirectoryExists($path);
        $result = $this->files->put(
            $path,
            Str\pad_left((string)$this->expiration($seconds), 10, '0').
            \serialize($value),
            true,
        );
        if ($result is nonnull && $result > 0) {
            $this->ensurePermissionsAreCorrect($path);
            return true;
        }
        return false;
    }

    // Stores the item only when the file is missing or expired, holding an
    // exclusive lock on the file while it checks.
    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $path = $this->path($key);
        $this->ensureCacheDirectoryExists($path);
        $file = new LockableFile($path, 'c+');
        try {
            $file->getExclusiveLock();
        } catch (LockTimeoutException $_) {
            $file->close();
            return false;
        }
        $expire = $file->read(10);
        if ($expire === '' || $this->currentTime() >= (int)$expire) {
            $file->truncate()
                ->write(
                    Str\pad_left((string)$this->expiration($seconds), 10, '0').
                    \serialize($value),
                )
                ->close();
            $this->ensurePermissionsAreCorrect($path);
            return true;
        }
        $file->close();
        return false;
    }

    protected function ensureCacheDirectoryExists(string $path): void {
        $directory = \dirname($path);
        if (!$this->files->exists($directory)) {
            $this->files->makeDirectory($directory, 0777, true, true);
            // Two levels of directories are created (e.g. 7e/24), so both
            // are checked.
            $this->ensurePermissionsAreCorrect($directory);
            $this->ensurePermissionsAreCorrect(\dirname($directory));
        }
    }

    protected function ensurePermissionsAreCorrect(string $path): void {
        $permission = $this->filePermission;
        if ($permission is null) return;
        $current = $this->files->chmod($path);
        if ($current is string && \intval($current, 8) === $permission) return;
        $this->files->chmod($path, $permission);
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $raw = await $this->getPayload($key);
        $newValue = ArrayStore::toInteger($raw['data']) + $value;
        await $this->put($key, $newValue, $raw['time'] ?? 0);
        return $newValue;
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->increment($key, $value * -1);
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 0);
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): FileLock {
        $directory = $this->lockDirectory ?? $this->directory;
        $this->ensureCacheDirectoryExists($directory);
        return new FileLock(
            new FileStore(
                $this->files,
                $directory,
                $this->filePermission,
                $this->clock,
            ),
            'file-store-lock:'.$name,
            $seconds,
            $owner,
        );
    }

    public function restoreLock(string $name, string $owner): FileLock {
        return $this->lock($name, 0, $owner);
    }

    // Extends the lock item's expiry if $expectedOwner still holds it.
    public function refreshIfOwned(
        string $key,
        string $expectedOwner,
        int $seconds,
    ): bool {
        $path = $this->path($key);
        $this->ensureCacheDirectoryExists($path);
        $file = new LockableFile($path, 'c+');
        try {
            $file->getExclusiveLock();
        } catch (LockTimeoutException $_) {
            $file->close();
            return false;
        }
        $contents = $file->read();
        if (Str\length($contents) < 10) {
            $file->close();
            return false;
        }
        $expire = (int)Str\slice($contents, 0, 10);
        $currentOwner = \unserialize(Str\slice($contents, 10));
        if (
            $currentOwner !== $expectedOwner || $this->currentTime() >= $expire
        ) {
            $file->close();
            return false;
        }
        $file->truncate()
            ->write(
                (string)$this->expiration($seconds).\serialize($expectedOwner),
            )
            ->close();
        $this->ensurePermissionsAreCorrect($path);
        return true;
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $payload = await $this->getPayload($this->getPrefix().$key);
        if ($payload['data'] is null) return false;
        return await $this->put($key, $payload['data'], $seconds);
    }

    public async function forget(string $key): Awaitable<bool> {
        $file = $this->path($key);
        if ($this->files->exists($file)) {
            $forgotten = $this->files->delete($file);
            if ($forgotten) {
                $created =
                    $this->path(Repository::FLEXIBLE_CREATED_KEY_PREFIX.$key);
                if ($this->files->exists($created))
                    $this->files->delete($created);
            }
            return $forgotten;
        }
        return false;
    }

    public async function flush(): Awaitable<bool> {
        if (!$this->files->isDirectory($this->directory)) return false;
        foreach ($this->files->directories($this->directory) as $directory) {
            $deleted = $this->files->deleteDirectory($directory);
            if (!$deleted || $this->files->exists($directory)) return false;
        }
        return true;
    }

    public async function flushLocks(): Awaitable<bool> {
        $lockDirectory = $this->lockDirectory;
        if ($lockDirectory is null || !$this->hasSeparateLockStore()) {
            throw new \RuntimeException(
                'Flushing locks is only supported when the lock store is separate from the cache store.',
            );
        }
        if (!$this->files->isDirectory($lockDirectory)) return false;
        foreach ($this->files->directories($lockDirectory) as $directory) {
            $deleted = $this->files->deleteDirectory($directory);
            if (!$deleted || $this->files->exists($directory)) return false;
        }
        return true;
    }

    // The item and its remaining seconds, deleting the file once expired
    // or unreadable.
    protected async function getPayload(
        string $key,
    ): Awaitable<FileStorePayload> {
        $path = $this->path($key);
        try {
            $contents = $this->files->get($path, true);
        } catch (\Exception $_) {
            return $this->emptyPayload();
        }
        $expire = (int)Str\slice($contents, 0, 10);
        if ($this->currentTime() >= $expire) {
            await $this->forget($key);
            return $this->emptyPayload();
        }
        $serialized = Str\slice($contents, 10);
        $data = \unserialize($serialized);
        if ($data === false && $serialized !== \serialize(false)) {
            await $this->forget($key);
            return $this->emptyPayload();
        }
        return shape('data' => $data, 'time' => $expire - $this->currentTime());
    }

    protected function emptyPayload(): FileStorePayload {
        return shape('data' => null, 'time' => null);
    }

    // The item's file: two directory levels from the key's SHA-1.
    public function path(string $key): string {
        $hash = \hash('sha1', $key) as string;
        $parts = Vec\take(Str\chunk($hash, 2), 2);
        return $this->directory.'/'.Str\join($parts, '/').'/'.$hash;
    }

    protected function expiration(int $seconds): int {
        $time = $this->availableAt($seconds);
        return $seconds === 0 || $time > 9999999999 ? 9999999999 : $time;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getFilesystem(): Filesystem {
        return $this->files;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDirectory(): string {
        return $this->directory;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDirectory(string $directory): this {
        $this->directory = $directory;
        return $this;
    }

    public function setLockDirectory(?string $lockDirectory): this {
        $this->lockDirectory = $lockDirectory;
        return $this;
    }

    public function getPrefix(): string {
        return '';
    }

    public function hasSeparateLockStore(): bool {
        $lockDirectory = $this->lockDirectory;
        return $lockDirectory is nonnull && $lockDirectory !== $this->directory;
    }
}
