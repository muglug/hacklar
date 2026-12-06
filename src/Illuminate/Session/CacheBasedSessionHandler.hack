namespace Illuminate\Session;

use namespace HH\Lib\Str;
final class CacheBasedSessionHandler implements \Hacklar\SessionStore {
    public function __construct(private \Hacklar\Redis $redis) {}
    private function key(string $id): string {
        return $this->redis->key('{sessions}', $id);
    }
    public async function read(string $id): Awaitable<?\Hacklar\SessionEntry> {
        $value = await $this->redis->command(vec['GET', $this->key($id)]);
        if ($value is null) return null;
        $bytes = $value as string;
        return shape(
            'revision' => Str\slice($bytes, 0, 32),
            'contents' => Str\slice($bytes, 32),
        );
    }
    public async function write(
        string $id,
        \Hacklar\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        invariant(
            await $this->redis->command(vec[
                'SET',
                $this->key($id),
                $entry['revision'].$entry['contents'],
                'EX',
                (string)$ttl,
            ]) ===
                'OK',
            'Redis session write failed',
        );
    }
    public async function destroy(string $id): Awaitable<void> {
        await $this->redis->command(vec['DEL', $this->key($id)]);
    }
}
