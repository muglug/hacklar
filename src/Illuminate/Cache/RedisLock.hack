namespace Illuminate\Cache;

final class RedisLock extends Lock {
    // $name is the full Redis key, including any store prefix.
    public function __construct(
        protected \Illuminate\Redis\Connections\Connection $redis,
        string $name,
        int $seconds,
        ?string $owner = null,
    ) {
        parent::__construct($name, $seconds, $owner);
    }

    public async function acquire(): Awaitable<bool> {
        $key = $this->redis->prefixed($this->name);
        if ($this->seconds > 0)
            return await $this->redis->command(vec[
                'SET',
                $key,
                $this->owner,
                'EX',
                (string)$this->seconds,
                'NX',
            ]) ===
                'OK';
        return
            await $this->redis->command(vec['SETNX', $key, $this->owner]) === 1;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */

    <<__Override>>
    public async function refresh(?int $seconds = null): Awaitable<bool> {
        $seconds ??= $this->seconds;
        $reply = await $this->redis->command(vec[
            'EVAL',
            LuaScripts::refreshLock(),
            '1',
            $this->redis->prefixed($this->name),
            $this->owner,
            (string)$seconds,
        ]);
        return $reply is int && $reply !== 0;
    }

    public async function release(): Awaitable<bool> {
        $reply = await $this->redis->command(vec[
            'EVAL',
            LuaScripts::releaseLock(),
            '1',
            $this->redis->prefixed($this->name),
            $this->owner,
        ]);
        return $reply is int && $reply !== 0;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function forceRelease(): Awaitable<void> {
        await $this->redis
            ->command(vec['DEL', $this->redis->prefixed($this->name)]);
    }

    // Get the name of the Redis connection being used to manage the lock.
    public function getConnectionName(): ?string {
        return $this->redis->getName();
    }

    protected async function getCurrentOwner(): Awaitable<?string> {
        $owner = await $this->redis
            ->command(vec['GET', $this->redis->prefixed($this->name)]);
        return $owner is string ? $owner : null;
    }
}
