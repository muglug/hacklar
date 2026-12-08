namespace Illuminate\Cache;

use namespace HH\Lib\Str;
use type Illuminate\Contracts\Cache\Store;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's RedisTagSet extends it. */
<<__Sealed(RedisTagSet::class)>>
class TagSet {
    public function __construct(
        protected Store $store,
        protected vec<string> $names = vec[],
    ) {}

    // Resets every tag, orphaning the items stored under them.
    public async function reset(): Awaitable<void> {
        foreach ($this->names as $name) {
            await $this->resetTag($name);
        }
    }

    // Gives the tag a new identifier and returns it.
    public async function resetTag(string $name): Awaitable<string> {
        $id = Str\replace(\uniqid('', true) as string, '.', '');
        await $this->store->forever($this->tagKey($name), $id);
        return $id;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function flush(): Awaitable<void> {
        foreach ($this->names as $name) {
            await $this->flushTag($name);
        }
    }

    public async function flushTag(string $name): Awaitable<void> {
        await $this->store->forget($this->tagKey($name));
    }

    // The tags' identifiers joined into one namespace.
    public async function getNamespace(): Awaitable<string> {
        return Str\join(await $this->tagIds(), '|');
    }

    protected async function tagIds(): Awaitable<vec<string>> {
        $ids = vec[];
        foreach ($this->names as $name) {
            $ids[] = await $this->tagId($name);
        }
        return $ids;
    }

    public async function tagId(string $name): Awaitable<string> {
        $id = await $this->store->get($this->tagKey($name));
        if ($id is string && $id !== '' && $id !== '0') return $id;
        if ($id is int && $id !== 0) return (string)$id;
        return await $this->resetTag($name);
    }

    public function tagKey(string $name): string {
        return 'tag:'.$name.':key';
    }

    public function getNames(): vec<string> {
        return $this->names;
    }
}
