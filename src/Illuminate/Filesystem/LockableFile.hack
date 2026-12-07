namespace Illuminate\Filesystem;

use type Illuminate\Contracts\Filesystem\LockTimeoutException;

/**
 * Laravel's Illuminate\Filesystem\LockableFile: a file handle with flock
 * locks. Where fopen fails (PHP leaves a false handle), the constructor
 * throws a RuntimeException.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API; Laravel's FileStore uses it. */
final class LockableFile {
    // The file resource.
    protected resource $handle;

    // The file path.
    protected string $path;

    // Indicates if the file is locked.
    protected bool $isLocked = false;

    // Create a new File instance.
    public function __construct(string $path, string $mode) {
        $this->path = $path;

        $this->ensureDirectoryExists($path);
        $this->handle = $this->createResource($path, $mode);
    }

    // Create the file's directory if necessary. Private, not protected:
    // Hack calls only private methods before every property is set.
    private function ensureDirectoryExists(string $path): void {
        $directory = \dirname($path);
        if (!\file_exists($directory)) {
            \mkdir($directory, 0777, true);
        }
    }

    // Create the file resource. Laravel assigns the handle here; Hack's
    // typed property is assigned from the result. Private, as above.
    private function createResource(string $path, string $mode): resource {
        $handle = \fopen($path, $mode);
        if (!($handle is resource)) {
            throw new \RuntimeException(
                'Unable to open file at path ['.$path.'].',
            );
        }
        return $handle;
    }

    // Read the file contents.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function read(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $length = null,
    ): string {
        \clearstatcache();

        $size = $this->size();
        $read = \fread($this->handle, $length ?? ($size > 0 ? $size : 1));
        return $read is string ? $read : '';
    }

    // Get the file size.
    public function size(): int {
        return \filesize($this->path) as int;
    }

    // Write to the file.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's writes are fluent. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function write(string $contents): this {
        \fwrite($this->handle, $contents);

        \fflush($this->handle);

        return $this;
    }

    // Truncate the file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function truncate(): this {
        \rewind($this->handle);

        \ftruncate($this->handle, 0);

        return $this;
    }

    // Get a shared lock on the file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSharedLock(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $block = false,
    ): this {
        $wouldBlock = false;
        if (
            !\flock(
                $this->handle,
                \LOCK_SH | ($block ? 0 : \LOCK_NB),
                /* HAKANA_IGNORE[UnusedInoutAssignment] Failure is the signal. */
                inout $wouldBlock,
            )
        ) {
            throw new LockTimeoutException(
                'Unable to acquire file lock at path ['.$this->path.'].',
            );
        }

        $this->isLocked = true;

        return $this;
    }

    // Get an exclusive lock on the file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getExclusiveLock(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $block = false,
    ): this {
        $wouldBlock = false;
        if (
            !\flock(
                $this->handle,
                \LOCK_EX | ($block ? 0 : \LOCK_NB),
                /* HAKANA_IGNORE[UnusedInoutAssignment] Failure is the signal. */
                inout $wouldBlock,
            )
        ) {
            throw new LockTimeoutException(
                'Unable to acquire file lock at path ['.$this->path.'].',
            );
        }

        $this->isLocked = true;

        return $this;
    }

    // Release the lock on the file.
    public function releaseLock(): this {
        $wouldBlock = false;
        \flock(
            $this->handle,
            \LOCK_UN,
            /* HAKANA_IGNORE[UnusedInoutAssignment] Unlocking. */
            inout $wouldBlock,
        );

        $this->isLocked = false;

        return $this;
    }

    // Close the file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function close(): bool {
        if ($this->isLocked) {
            $this->releaseLock();
        }

        return \fclose($this->handle);
    }
}
