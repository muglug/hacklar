namespace Illuminate\Cache;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Contracts\Filesystem\Filesystem;

/**
 * Laravel's cache store on a filesystem disk: each item is a file named by
 * the SHA-1 of the prefixed key under $directory, holding a ten-digit
 * expiry timestamp followed by the serialized value. The disk contract's
 * delete() returns nothing here, so forget() checks that the item exists
 * first. Laravel's serializable-classes option is not ported (HHVM's
 * unserialize() has no allowed_classes option). A frozen Hacklar\Clock
 * stands in for Carbon's test clock.
 */
final class StorageStore implements \HackCompat\Cache\AddsItems {
    use \Illuminate\Support\InteractsWithTime;
    use RetrievesMultipleKeys;

    // The cache directory on the disk.
    protected string $directory;

    // Create a new storage store instance.
    public function __construct(
        protected Filesystem $disk,
        string $directory = '',
        protected string $prefix = '',
        protected ?\Hacklar\Clock $clock = null,
    ) {
        $this->directory = Str\trim($directory, '/');
    }

    protected function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    // Retrieve an item from the cache by key.
    public async function get(string $key): Awaitable<mixed> {
        return (await $this->getPayload($key))['data'];
    }

    // Store an item in the cache for a given number of seconds.
    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        await $this->disk->write(
            $this->path($key),
            (string)$this->expiration($seconds).\serialize($value),
        );
        return true;
    }

    // Store an item in the cache if the key doesn't exist.
    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        if ((await $this->get($key)) is nonnull) return false;
        return await $this->put($key, $value, $seconds);
    }

    // Increment the value of an item in the cache.
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $raw = await $this->getPayload($key);
        $newValue = ArrayStore::toInteger($raw['data']) + $value;
        await $this->put($key, $newValue, $raw['time'] ?? 0);
        return $newValue;
    }

    // Decrement the value of an item in the cache.
    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->increment($key, $value * -1);
    }

    // Store an item in the cache indefinitely.
    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 0);
    }

    // Adjust the expiration time of a cached item.
    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $payload = await $this->getPayload($key);
        if ($payload['data'] is null) return false;
        return await $this->put($key, $payload['data'], $seconds);
    }

    // Remove an item from the cache.
    public async function forget(string $key): Awaitable<bool> {
        $path = $this->path($key);
        if ((await $this->disk->stat($path)) is null) return false;
        await $this->disk->delete($path);
        $created = $this->path(Repository::FLEXIBLE_CREATED_KEY_PREFIX.$key);
        if ((await $this->disk->stat($created)) is nonnull)
            await $this->disk->delete($created);
        return true;
    }

    // Remove all items from the cache.
    public async function flush(): Awaitable<bool> {
        if ($this->directory === '') {
            foreach (await $this->disk->files('', true) as $file)
                await $this->disk->delete($file);
            return true;
        }
        await $this->disk->deleteDirectory($this->directory);
        await $this->disk->makeDirectory($this->directory);
        return true;
    }

    // Retrieve an item and its remaining lifetime from the cache by key.
    protected async function getPayload(
        string $key,
    ): Awaitable<FileStorePayload> {
        try {
            $contents = await $this->disk->read($this->path($key));
        } catch (\Exception $_) {
            return $this->emptyPayload();
        }
        if ($contents is null) return $this->emptyPayload();
        $expire = (int)Str\slice($contents, 0, 10);
        if ($this->currentTime() >= $expire) {
            await $this->forget($key);
            return $this->emptyPayload();
        }
        $serialized = Str\slice($contents, 10);
        $data = $this->unserialize($serialized);
        if ($data === false && $serialized !== \serialize(false)) {
            await $this->forget($key);
            return $this->emptyPayload();
        }
        return shape('data' => $data, 'time' => $expire - $this->currentTime());
    }

    // Unserialize the given value.
    protected function unserialize(string $value): mixed {
        return \unserialize($value);
    }

    // Get a default empty payload for the cache.
    protected function emptyPayload(): FileStorePayload {
        return shape('data' => null, 'time' => null);
    }

    // Get the full path for the given cache key: two directory levels
    // from the prefixed key's SHA-1.
    public function path(string $key): string {
        $hash = \hash('sha1', $this->prefix.$key) as string;
        $parts = Vec\take(Str\chunk($hash, 2), 2);
        return
            Str\trim($this->directory.'/'.Str\join($parts, '/').'/'.$hash, '/');
    }

    // Get the expiration time based on the given seconds.
    protected function expiration(int $seconds): int {
        $time = $this->availableAt($seconds);
        return $seconds === 0 || $time > 9999999999 ? 9999999999 : $time;
    }

    // Get the disk instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDisk(): Filesystem {
        return $this->disk;
    }

    // Get the working directory of the cache.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDirectory(): string {
        return $this->directory;
    }

    // Get the cache key prefix.
    public function getPrefix(): string {
        return $this->prefix;
    }

    // Set the cache key prefix.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPrefix(string $prefix): void {
        $this->prefix = $prefix;
    }
}
