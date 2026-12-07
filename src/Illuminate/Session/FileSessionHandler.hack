namespace Illuminate\Session;

use namespace HH\Lib\{C, File, Regex, Str};
use type Illuminate\Filesystem\LocalFilesystemAdapter;
use type Hacklar\{Clock, SessionEntry, SessionGarbageCollector};

type StoredFileSession = shape(
    'written' => int,
    'expires' => int,
    'entry' => SessionEntry,
);

final class FileSessionHandler implements SessionGarbageCollector {
    use \HackCompat\Session\SessionHandlerLifecycle;
    const string FILE_PREFIX = 'session-';
    const string FORMAT = 'LARA1';

    private string $directory;
    private LocalFilesystemAdapter $disk;
    private Clock $clock;

    public function __construct(string $directory, ?Clock $clock = null) {
        $root = $directory === '' ? null : \realpath($directory);
        invariant(
            $root is string &&
                \is_dir($root) &&
                \is_readable($root) &&
                \is_writable($root),
            'Session directory must exist and be readable and writable',
        );
        $this->directory = $root;
        $this->disk = new LocalFilesystemAdapter($root);
        $this->clock = $clock ?? new Clock();
    }

    public function validateId(string $id): bool {
        if ($id === '') return false;
        return $this->locked(
            File\LockType::SHARED,
            () ==> $this->isSessionFile(self::key($id)),
        );
    }

    public async function read(string $sessionId): Awaitable<?SessionEntry> {
        if ($sessionId === '') return null;
        return $this->locked(File\LockType::SHARED, () ==> {
            $session = $this->readFile(self::key($sessionId));
            return $session is nonnull &&
                $session['expires'] >= $this->clock->timestamp()
                ? $session['entry']
                : null;
        });
    }

    public async function write(
        string $id,
        SessionEntry $entry,
        int $ttl,
    ): Awaitable<void> {
        invariant(
            $id !== '' && $ttl > 0,
            'Invalid file session ID or lifetime',
        );
        $this->locked(File\LockType::EXCLUSIVE, () ==> {
            $now = $this->clock->timestamp();
            invariant(
                $now <= \PHP_INT_MAX - $ttl,
                'Session expiration overflows',
            );
            $revision = $entry['revision'];
            $header = Str\join(
                vec[
                    self::FORMAT,
                    (string)$now,
                    (string)($now + $ttl),
                    (string)Str\length($revision),
                ],
                "\n",
            );
            $this->disk->put(
                self::key($id),
                $header."\n".$revision.$entry['contents'],
            );
        });
    }

    public async function destroy(string $sessionId): Awaitable<void> {
        if ($sessionId === '') return;
        $this->locked(File\LockType::EXCLUSIVE, () ==> {
            $this->unlinkSession(self::key($sessionId));
        });
    }

    public function gc(int $lifetime): int {
        $now = $this->clock->timestamp();
        invariant(
            $lifetime >= 0 && $now >= \PHP_INT_MIN + $lifetime,
            'Invalid session collection lifetime',
        );
        $cutoff = $now - $lifetime;
        $files = \scandir($this->directory);
        invariant($files is vec<_>, 'Cannot list session directory');
        $deleted = 0;
        foreach ($files as $file) {
            if (
                !($file is string) ||
                !Regex\matches($file, re'/^session-[a-f0-9]{64}$/D')
            ) continue;

            // Recheck the published file under the same lock used by writers.
            $removed = $this->locked(File\LockType::EXCLUSIVE, () ==> {
                $session = $this->readFile($file);
                return $session is nonnull &&
                    (
                        $session['expires'] < $now ||
                        $session['written'] < $cutoff
                    ) &&
                    $this->unlinkSession($file);
            });
            if ($removed) $deleted++;
        }
        return $deleted;
    }

    private static function key(string $id): string {
        return self::FILE_PREFIX.(\hash('sha256', $id) as string);
    }

    private function isSessionFile(string $key): bool {
        $path = $this->directory.'/'.$key;
        return !\is_link($path) && \is_file($path);
    }

    private function unlinkSession(string $key): bool {
        if (!$this->isSessionFile($key)) return false;
        invariant(
            \unlink($this->directory.'/'.$key),
            'Cannot remove session file',
        );
        return true;
    }

    private function readFile(string $key): ?StoredFileSession {
        $bytes = $this->disk->get($key);
        if ($bytes is null) return null;
        $parts = Str\split($bytes, "\n", 5);
        if (C\count($parts) !== 5 || $parts[0] !== self::FORMAT) return null;

        $written = (int)$parts[1];
        $expires = (int)$parts[2];
        $length = (int)$parts[3];
        $payload = $parts[4];
        if (
            (string)$written !== $parts[1] ||
            (string)$expires !== $parts[2] ||
            $expires <= $written ||
            (string)$length !== $parts[3] ||
            $length < 0 ||
            $length > Str\length($payload)
        ) return null;

        return shape(
            'written' => $written,
            'expires' => $expires,
            'entry' => shape(
                'revision' => Str\slice($payload, 0, $length),
                'contents' => Str\slice($payload, $length),
            ),
        );
    }

    private function locked<T>(
        File\LockType $mode,
        (function(): T) $operation,
    ): T {
        $path = $this->directory.'/.session.lock';
        \clearstatcache();
        invariant(
            !\is_link($path) && (!\file_exists($path) || \is_file($path)),
            'Invalid session lock file',
        );
        $handle =
            File\open_read_write($path, File\WriteMode::OPEN_OR_CREATE, 0600);
        using ($handle->closeWhenDisposed()) {
            using ($handle->lock($mode)) {
                \clearstatcache();
                return $operation();
            }
        }
    }
}
