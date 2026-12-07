namespace Illuminate\Session;

use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Filesystem\Filesystem;
use type Hacklar\Clock;

final class FileSessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    private Clock $clock;

    // Laravel reads the time from Carbon's global test clock; here the
    // handler takes the clock it reads.
    public function __construct(
        protected Filesystem $files,
        protected string $path,
        protected int $minutes,
        ?Clock $clock = null,
    ) {
        $this->clock = $clock ?? new Clock();
    }

    public function validateId(string $id): bool {
        return $this->files->isFile($this->path.'/'.$id);
    }

    public async function read(string $sessionId): Awaitable<string> {
        $path = $this->path.'/'.$sessionId;
        if (!$this->files->isFile($path)) return '';
        $modified = $this->files->lastModified($path);
        return $modified is nonnull &&
            $modified >= $this->clock->timestamp() - $this->minutes * 60
            ? $this->files->sharedGet($path)
            : '';
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $this->files->put($this->path.'/'.$sessionId, $data, true);
        return true;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        $this->files->delete($this->path.'/'.$sessionId);
        return true;
    }

    // Laravel finds the files with Symfony Finder's date filter; the
    // files modified at least $lifetime seconds ago are removed.
    public async function gc(int $lifetime): Awaitable<int> {
        $expiration = $this->clock->timestamp() - $lifetime;
        $deletedSessions = 0;
        foreach ($this->files->files($this->path) as $file) {
            if ($file->getMTime() > $expiration) continue;
            $this->files->delete($file->getRealPath());
            $deletedSessions++;
        }
        return $deletedSessions;
    }
}
