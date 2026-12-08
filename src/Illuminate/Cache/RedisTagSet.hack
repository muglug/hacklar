namespace Illuminate\Cache;

use namespace HH\Lib\{C, Vec};

/**
 * Laravel's Illuminate\Cache\RedisTagSet: each tag is a sorted set of the
 * item keys stored under it, scored by expiry (-1 forever). entries()
 * returns the keys as a vec rather than a LazyCollection. The connection's
 * own prefix is applied ahead of the store prefix, as phpredis'
 * OPT_PREFIX does.
 */
final class RedisTagSet extends TagSet {
    public function __construct(
        protected RedisStore $redisStore,
        vec<string> $names = vec[],
    ) {
        parent::__construct($redisStore, $names);
    }

    // Add a reference entry to the tag set's underlying sorted set.
    public async function addEntry(
        string $key,
        ?int $ttl = null,
        ?string $updateWhen = null,
    ): Awaitable<void> {
        $score = $ttl is null ? -1 : \time() + $ttl;
        $connection = $this->redisStore->connection();
        $prefix = $this->redisStore->getPrefix();
        foreach (await $this->tagIds() as $tagKey) {
            $command = vec['ZADD', $connection->prefixed($prefix.$tagKey)];
            if ($updateWhen is nonnull) $command[] = $updateWhen;
            $command[] = (string)$score;
            $command[] = $key;
            await $connection->command($command);
        }
    }

    // Get all of the cache entry keys for the tag set.
    public async function entries(): Awaitable<vec<string>> {
        $connection = $this->redisStore->connection();
        $prefix = $this->redisStore->getPrefix();
        $entries = vec[];
        foreach (await $this->tagIds() as $tagKey) {
            $cursor = '0';
            do {
                $results = await $connection->request(vec[
                    'ZSCAN',
                    $connection->prefixed($prefix.$tagKey),
                    $cursor,
                    'MATCH',
                    '*',
                    'COUNT',
                    '1000',
                ]);
                if (!($results is vec<_>) || C\count($results) !== 2) break;
                $cursor = (string)$results[0];
                $members = $results[1];
                if (!($members is vec<_>)) break;
                // ZSCAN replies with member, score pairs.
                foreach ($members as $index => $member) {
                    if ($index % 2 === 0) $entries[] = (string)$member;
                }
            } while ($cursor !== '0');
        }
        return vec(keyset($entries));
    }

    // Remove the stale entries from the tag set.
    public async function flushStaleEntries(): Awaitable<void> {
        $connection = $this->redisStore->connection();
        $prefix = $this->redisStore->getPrefix();
        $now = (string)\time();
        $commands = Vec\map(
            await $this->tagIds(),
            $tagKey ==> vec[
                'ZREMRANGEBYSCORE',
                $connection->prefixed($prefix.$tagKey),
                '0',
                $now,
            ],
        );
        if (C\is_empty($commands)) return;
        await $connection->pipeline($commands);
    }

    // Flush the tag from the cache.
    <<__Override>>
    public async function flushTag(string $name): Awaitable<void> {
        await $this->resetTag($name);
    }

    // Reset the tag and return the new tag identifier.
    <<__Override>>
    public async function resetTag(string $name): Awaitable<string> {
        await $this->redisStore->forget($this->tagKey($name));
        return await $this->tagId($name);
    }

    // Get the unique tag identifier for a given tag.
    <<__Override>>
    public async function tagId(string $name): Awaitable<string> {
        return 'tag:'.$name.':entries';
    }

    // Get the tag identifier key for a given tag.
    <<__Override>>
    public function tagKey(string $name): string {
        return 'tag:'.$name.':entries';
    }
}
