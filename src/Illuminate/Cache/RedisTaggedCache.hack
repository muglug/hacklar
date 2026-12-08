namespace Illuminate\Cache;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Cache\Events\{CacheFlushed, CacheFlushing};

/**
 * Laravel's Illuminate\Cache\RedisTaggedCache: items written through the
 * tags are recorded in each tag's sorted set (RedisTagSet), so flush()
 * deletes exactly those items and flushStale() prunes expired entries.
 * Laravel's many() override reads through a pipeline; the inherited
 * many() reads the tagged keys with one MGET, which RedisStore already
 * splits for clusters.
 */
final class RedisTaggedCache extends TaggedCache {
    public function __construct(
        protected RedisStore $redisStore,
        protected RedisTagSet $redisTags,
    ) {
        parent::__construct($redisStore, $redisTags);
    }

    // Store an item in the cache if the key does not exist.
    <<__Override>>
    public async function add(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        $seconds = $ttl is null ? null : $this->getSeconds($ttl);
        $result = await parent::add($key, $value, $ttl);
        if ($result && $seconds is nonnull && $seconds > 0)
            await $this->redisTags
                ->addEntry(await $this->itemKey($key), $seconds);
        return $result;
    }

    // Store an item in the cache.
    <<__Override>>
    public async function put(
        string $key,
        mixed $value,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is null) return await $this->forever($key, $value);
        $seconds = $this->getSeconds($ttl);
        $result = await parent::put($key, $value, $ttl);
        if ($result && $seconds > 0)
            await $this->redisTags
                ->addEntry(await $this->itemKey($key), $seconds);
        return $result;
    }

    // Set the expiration of a cached item.
    <<__Override>>
    public async function touch(string $key, Ttl $ttl): Awaitable<bool> {
        $seconds = $this->getSeconds($ttl);
        $result = await parent::touch($key, $ttl);
        if ($result && $seconds > 0)
            await $this->redisTags
                ->addEntry(await $this->itemKey($key), $seconds);
        return $result;
    }

    // Increment the value of an item in the cache.
    <<__Override>>
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $result = await parent::increment($key, $value);
        if ($result !== false)
            await $this->redisTags
                ->addEntry(await $this->itemKey($key), null, 'NX');
        return $result;
    }

    // Decrement the value of an item in the cache.
    <<__Override>>
    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $result = await parent::decrement($key, $value);
        if ($result !== false)
            await $this->redisTags
                ->addEntry(await $this->itemKey($key), null, 'NX');
        return $result;
    }

    // Store an item in the cache indefinitely.
    <<__Override>>
    public async function forever(string $key, mixed $value): Awaitable<bool> {
        $result = await parent::forever($key, $value);
        if ($result)
            await $this->redisTags->addEntry(await $this->itemKey($key));
        return $result;
    }

    // Remove all items from the cache.
    <<__Override>>
    public async function flush(): Awaitable<bool> {
        $connection = $this->redisStore->connection();
        if ($connection->isCluster())
            return await $this->flushClusteredConnection();

        await $this->event(new CacheFlushing($this->getName()));

        $prefix = $this->redisStore->getPrefix();
        $cachePrefix = $connection->prefixed($prefix);
        $script = <<<'LUA'
local prefix = table.remove(ARGV, 1)

for i, key in ipairs(KEYS) do
    redis.call('DEL', key)

    for j, arg in ipairs(ARGV) do
        local zkey = string.gsub(key, prefix, "")
        redis.call('ZREM', arg, zkey)
    end
end
LUA;

        foreach ($this->redisTags->getNames() as $name) {
            $entries = await (new RedisTagSet($this->redisStore, vec[$name]))
                ->entries();
            foreach (Vec\chunk($entries, 1000) as $keysToBeDeleted) {
                await $connection->command(Vec\concat(
                    vec['EVAL', $script, (string)C\count($keysToBeDeleted)],
                    Vec\map($keysToBeDeleted, $key ==> $cachePrefix.$key),
                    vec[
                        Str\replace($cachePrefix, '-', '%-'),
                        $cachePrefix.await $this->redisTags->tagId($name),
                    ],
                ));
            }
        }

        await $this->event(new CacheFlushed($this->getName()));

        return true;
    }

    // Flush the tagged items and their tag sets one key at a time, as a
    // cluster cannot delete keys from different slots together.
    protected async function flushClusteredConnection(): Awaitable<bool> {
        await $this->event(new CacheFlushing($this->getName()));
        await $this->flushValues();
        await $this->redisTags->flush();
        await $this->event(new CacheFlushed($this->getName()));
        return true;
    }

    // Flush the individual cache entries for the tags.
    protected async function flushValues(): Awaitable<void> {
        $connection = $this->redisStore->connection();
        $prefix = $this->redisStore->getPrefix();
        foreach (await $this->redisTags->entries() as $key) {
            await $connection->command(
                vec['DEL', $connection->prefixed($prefix.$key)],
            );
        }
    }

    // Remove all stale reference entries from the tag set.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function flushStale(): Awaitable<bool> {
        await $this->redisTags->flushStaleEntries();
        return true;
    }
}
