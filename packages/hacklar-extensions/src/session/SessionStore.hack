namespace Hacklar;

use namespace HH\Lib\Str;
type SessionEntry = shape('revision' => string, 'contents' => string);
interface SessionStore {
    public function read(string $id): Awaitable<?\Hacklar\SessionEntry>;
    public function write(
        string $id,
        \Hacklar\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void>;
    public function destroy(string $id): Awaitable<void>;
}
