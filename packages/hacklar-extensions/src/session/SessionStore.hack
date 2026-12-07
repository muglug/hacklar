namespace Hacklar;

use type Illuminate\Http\Request;

type SessionEntry = shape('revision' => string, 'contents' => string);
case type SessionGcResult = int | Awaitable<int>;

interface SessionStore {
    public function read(string $id): Awaitable<?\Hacklar\SessionEntry>;
    public function write(
        string $id,
        \Hacklar\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void>;
    public function destroy(string $id): Awaitable<void>;
}

interface SessionGarbageCollector extends SessionStore {
    public function gc(int $lifetime): SessionGcResult;
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Custom session handlers can bind request-local state. */
interface RequestAwareSessionStore extends SessionStore {
    public function forRequest(Request $request): this;
}
