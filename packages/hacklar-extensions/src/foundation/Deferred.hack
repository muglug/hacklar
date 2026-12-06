namespace Hacklar;
final class FlexibleCache {
    public function __construct(
        private \Illuminate\Contracts\Cache\Store $cache,
        private \Hacklar\LockBackend $locks,
    ) {}
    public async function remember(
        string $key,
        int $fresh,
        int $lifetime,
        \Illuminate\Support\Defer\DeferredCallbackCollection $defer,
        (function(): Awaitable<string>) $load,
    ): Awaitable<string> {
        invariant(
            $fresh >= 0 && $lifetime > $fresh,
            'Invalid fresh and stale intervals',
        );
        $id = 'flexible:'.(\hash('sha256', $key) as string);
        $entry = (await $this->cache->get($id)) as ?string;
        $refresh = async () ==> {
            $value = await $load();
            await $this->cache->put(
                $id,
                (string)\time().
                ':'.
                \bin2hex(\HH\Lib\SecureRandom\string(8)).
                ':'.
                $value,
                $lifetime,
            );
            return $value;
        };
        if ($entry is null) return await $refresh();
        $parts = \HH\Lib\Str\split($entry, ':', 3);
        if (\Hacklar\Value::integer($parts[0]) + $fresh <= \time()) {
            $defer->once($id, async () ==> {
                $lock = await \Illuminate\Cache\Lock::acquire(
                    $this->locks,
                    $id,
                    60,
                );
                if ($lock is null) return;
                try {
                    if ((await $this->cache->get($id)) === $entry)
                        await $refresh();
                } finally {
                    await $lock->release();
                }
            });
        }
        return $parts[2];
    }
}
