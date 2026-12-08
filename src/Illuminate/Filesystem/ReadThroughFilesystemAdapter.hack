namespace Illuminate\Filesystem;

use namespace HH\Lib\{File, IO};
use type Illuminate\Contracts\Filesystem\Filesystem as FilesystemContract;

/**
 * Laravel's Illuminate\Filesystem\ReadThroughFilesystemAdapter: reads come
 * from the primary disk, then the fallback, promoting what the fallback
 * holds to the primary; writes go to the primary, and deletes to both.
 * Laravel's is a Flysystem adapter wrapped in a FilesystemAdapter; there is
 * no Flysystem here, so this is the disk itself, built on the two disks'
 * primitives, and it extends FilesystemAdapter for Laravel's disk methods.
 * Laravel's copy and throwOnPromotionFailure options are the Promotion
 * setting (NEVER copies nothing, REQUIRED throws), and a best-effort
 * promotion failure is logged. Visibility is per disk, so setVisibility()
 * and visibility() follow the configured visibility, as on every disk.
 */
final class ReadThroughFilesystemAdapter extends FilesystemAdapter {
    public function __construct(
        private \Hacklar\ConditionalDisk $primary,
        private FilesystemContract $fallback,
        private \Hacklar\Promotion $promotion,
        private \Illuminate\Log\Logger $logger,
        dict<string, mixed> $config = dict[],
    ) {
        parent::__construct($config);
    }

    // Determine if a file exists on either disk.
    <<__Override>>
    public async function fileExists(string $path): Awaitable<bool> {
        if (await $this->primary->stat($path) is nonnull) return true;
        return await $this->fallback->stat($path) is nonnull;
    }

    // Read a file, promoting it from the fallback disk when necessary.
    public async function read(string $path): Awaitable<?string> {
        $value = await $this->primary->read($path);
        if ($value is nonnull) return $value;
        $value = await $this->fallback->read($path);
        if (
            $value is nonnull && $this->promotion !== \Hacklar\Promotion::NEVER
        ) {
            try {
                await $this->primary->writeMissing($path, $value);
            } catch (\Throwable $error) {
                $this->handlePromotionFailure($path, $error);
            }
        }
        return $value;
    }

    // The disk that holds the file: the primary when it has it, else the
    // fallback.
    public async function readerFor(
        string $path,
    ): Awaitable<FilesystemContract> {
        if (await $this->primary->stat($path) is nonnull) return $this->primary;
        return $this->fallback;
    }

    public async function stat(string $key): Awaitable<?\Hacklar\FileMetadata> {
        $meta = await $this->primary->stat($key);
        if ($meta is nonnull) return $meta;
        return await $this->fallback->stat($key);
    }

    // Retrieve a file's visibility from the disk that holds it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function visibility(string $path): Awaitable<string> {
        return (await $this->readerFor($path))->getVisibility($path);
    }

    // Retrieve a file's size from the disk that holds it.
    public async function fileSize(string $path): Awaitable<int> {
        return await (await $this->readerFor($path))->size($path);
    }

    // List the contents of the primary disk, as Laravel does: files only
    // on the fallback are not listed until promoted.
    public function listContents(
        string $path,
        bool $deep,
    ): Awaitable<vec<string>> {
        return $this->primary->files($path, $deep);
    }

    public function files(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>> {
        return $this->listContents($directory, $recursive);
    }

    public function directories(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>> {
        return $this->primary->directories($directory, $recursive);
    }

    // Create a directory on the primary disk.
    public function createDirectory(string $path): Awaitable<void> {
        return $this->primary->makeDirectory($path);
    }

    public function makeDirectory(string $key): Awaitable<void> {
        return $this->createDirectory($key);
    }

    public async function directoryExists(string $path): Awaitable<bool> {
        if (await $this->primary->directoryExists($path)) return true;
        return await $this->fallback->directoryExists($path);
    }

    // Delete a directory from both disks.
    public async function deleteDirectory(string $path): Awaitable<void> {
        if (await $this->fallback->directoryExists($path))
            await $this->fallback->deleteDirectory($path);
        await $this->primary->deleteDirectory($path);
    }

    // Read a file stream, promoting it from the fallback disk when
    // necessary.
    public async function readStream(
        string $path,
    ): Awaitable<?IO\CloseableReadHandle> {
        $primary = await $this->primary->readStream($path);
        if ($primary is nonnull) return $primary;
        $source = await $this->fallback->readStream($path);
        if ($source is null || $this->promotion === \Hacklar\Promotion::NEVER)
            return $source;

        using $source->closeWhenDisposed();
        using $temporary = File\temporary_file('lara-promote-');
        $local = $temporary->getHandle();
        await \Hacklar\FileTransfer::pipe($source, $local);
        $local->seek(0);
        try {
            await $this->primary->writeMissingStream($path, $local);
        } catch (\Throwable $error) {
            $this->handlePromotionFailure($path, $error);
        }
        return File\open_read_only($local->getPath());
    }

    // Write a file stream to the primary disk.
    public function writeStream(
        string $key,
        IO\ReadHandle $source,
        ?int $limit = null,
    ): Awaitable<void> {
        return $this->primary->writeStream($key, $source, $limit);
    }

    // Write a file to the primary disk.
    public function write(string $path, string $contents): Awaitable<void> {
        return $this->primary->write($path, $contents);
    }

    // Delete a file from both disks.
    public async function delete(string $path): Awaitable<void> {
        if (await $this->fallback->stat($path) is nonnull)
            await $this->fallback->delete($path);
        await $this->primary->delete($path);
    }

    // Move a file on the primary disk and remove its fallback source.
    <<__Override>>
    public async function move(string $from, string $to): Awaitable<bool> {
        if (!await $this->moveOnPrimary($from, $to)) return false;
        if ($from === $to) return true;
        if (await $this->fallback->stat($from) is nonnull)
            await $this->fallback->delete($from);
        return true;
    }

    // Copy a file on the primary disk, reading it from the fallback disk
    // when necessary.
    <<__Override>>
    public async function copy(string $from, string $to): Awaitable<bool> {
        if (await $this->primary->stat($from) is nonnull)
            return await $this->primary->copy($from, $to);
        return await $this->copyFromFallback($from, $to);
    }

    // Move a file to its destination on the primary disk.
    protected async function moveOnPrimary(
        string $from,
        string $to,
    ): Awaitable<bool> {
        if (await $this->primary->stat($from) is nonnull)
            return await $this->primary->move($from, $to);
        return await $this->copyFromFallback($from, $to);
    }

    // Copy a file from the fallback disk to the primary disk; false when
    // the fallback lacks it or the primary refuses the write.
    protected async function copyFromFallback(
        string $from,
        string $to,
    ): Awaitable<bool> {
        $stream = await $this->fallback->readStream($from);
        if ($stream is null) return false;
        using $stream->closeWhenDisposed();
        try {
            await $this->primary->writeStream($to, $stream);
        } catch (\Hacklar\StoragePathError $e) {
            if ($this->throwsExceptions()) throw $e;
            $this->report($e);
            return false;
        }
        return true;
    }

    // Handle an exception encountered while promoting a file: rethrown when
    // promotion is required, else logged.
    protected function handlePromotionFailure(
        string $path,
        \Throwable $error,
    ): void {
        if ($this->promotion === \Hacklar\Promotion::REQUIRED) throw $error;
        $this->logger->log(
            \Hacklar\LogLevel::WARNING,
            'Storage promotion failed',
            dict['key' => $path, 'error' => $error->getMessage()],
        );
    }
}
