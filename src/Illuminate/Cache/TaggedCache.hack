namespace Illuminate\Cache;

use type Illuminate\Cache\Events\{
    CacheEvent,
    CacheFlushed,
    CacheFlushFailed,
    CacheFlushing,
};
use type Illuminate\Contracts\Cache\Store;

// A repository whose keys are namespaced by a set of tags.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's RedisTaggedCache extends it. */
<<__Sealed(MemoizedTaggedCache::class, RedisTaggedCache::class)>>
class TaggedCache extends Repository {
    public function __construct(Store $store, protected TagSet $tags) {
        parent::__construct($store);
    }

    <<__Override>>
    public async function putMany(
        dict<string, mixed> $values,
        ?Ttl $ttl = null,
    ): Awaitable<bool> {
        if ($ttl is null) return await $this->putManyForever($values);
        $manyResult = null;
        foreach ($values as $key => $value) {
            $result = await $this->put($key, $value, $ttl);
            $manyResult =
                $manyResult is null ? $result : $result && $manyResult;
        }
        return $manyResult ?? false;
    }

    <<__Override>>
    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return await $this->store
            ->increment(await $this->itemKey($key), $value);
    }

    <<__Override>>
    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return await $this->store
            ->decrement(await $this->itemKey($key), $value);
    }

    // Resets the tags, orphaning their items.
    <<__Override>>
    public async function flush(): Awaitable<bool> {
        await $this->event(new CacheFlushing($this->getName()));
        await $this->tags->reset();
        await $this->event(new CacheFlushed($this->getName()));
        return true;
    }

    <<__Override>>
    protected async function itemKey(string $key): Awaitable<string> {
        return await $this->taggedItemKey($key);
    }

    public async function taggedItemKey(string $key): Awaitable<string> {
        return \sha1(await $this->tags->getNamespace()).':'.$key;
    }

    <<__Override>>
    protected async function event(RepositoryEvent $event): Awaitable<void> {
        if (
            $event is CacheEvent ||
            $event is CacheFlushing ||
            $event is CacheFlushed ||
            $event is CacheFlushFailed
        ) {
            $event->setTags($this->tags->getNames());
        }
        await parent::event($event);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTags(): TagSet {
        return $this->tags;
    }
}
