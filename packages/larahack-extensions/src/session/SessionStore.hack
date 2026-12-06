namespace Lara;

use namespace HH\Lib\Str;
type SessionEntry = shape('revision' => string, 'contents' => string);
interface SessionStore {
    public function read(string $id): Awaitable<?\Lara\SessionEntry>;
    public function write(
        string $id,
        \Lara\SessionEntry $entry,
        int $ttl,
    ): Awaitable<void>;
    public function destroy(string $id): Awaitable<void>;
}
