namespace Illuminate\Filesystem;

use namespace HH\Lib\{File, IO, Vec};
final class ReadThroughFilesystemAdapter
    implements \Illuminate\Contracts\Filesystem\Filesystem {
    public function __construct(
        private \Hacklar\ConditionalDisk $primary,
        private \Illuminate\Contracts\Filesystem\Filesystem $fallback,
        private \Hacklar\Promotion $promotion,
        private \Illuminate\Log\Logger $logger,
    ) {}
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
                if ($this->promotion === \Hacklar\Promotion::REQUIRED)
                    throw $error;
                $this->logger->log(
                    \Hacklar\LogLevel::WARNING,
                    'Storage promotion failed',
                    dict['key' => $path, 'error' => $error->getMessage()],
                );
            }
        }
        return $value;
    }
    public async function sourceDisk(
        string $key,
    ): Awaitable<\Illuminate\Contracts\Filesystem\Filesystem> {
        if (await $this->primary->stat($key) is nonnull) return $this->primary;
        return $this->fallback;
    }
    public async function stat(string $key): Awaitable<?\Hacklar\FileMetadata> {
        $meta = await $this->primary->stat($key);
        if ($meta is nonnull) return $meta;
        return await $this->fallback->stat($key);
    }
    public async function files(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>> {
        concurrent {
            $a = await $this->primary->files($directory, $recursive);
            $b = await $this->fallback->files($directory, $recursive);
        }
        return \HH\Lib\Vec\sort(keyset(\HH\Lib\Vec\concat($a, $b)));
    }
    public async function directories(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>> {
        concurrent {
            $a = await $this->primary->directories($directory, $recursive);
            $b = await $this->fallback->directories($directory, $recursive);
        }
        return Vec\sort(keyset(Vec\concat($a, $b)));
    }
    public function makeDirectory(string $key): Awaitable<void> {
        return $this->primary->makeDirectory($key);
    }
    public async function directoryExists(string $path): Awaitable<bool> {
        if (await $this->primary->directoryExists($path)) return true;
        return await $this->fallback->directoryExists($path);
    }
    public async function deleteDirectory(string $path): Awaitable<void> {
        await $this->fallback->deleteDirectory($path);
        await $this->primary->deleteDirectory($path);
    }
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
            if ($this->promotion === \Hacklar\Promotion::REQUIRED) throw $error;
            $this->logger->log(
                \Hacklar\LogLevel::WARNING,
                'Storage promotion failed',
                dict['key' => $path, 'error' => $error->getMessage()],
            );
        }
        return File\open_read_only($local->getPath());
    }
    public function writeStream(
        string $key,
        IO\ReadHandle $source,
        ?int $limit = null,
    ): Awaitable<void> {
        return $this->primary->writeStream($key, $source, $limit);
    }
    public function write(string $path, string $contents): Awaitable<void> {
        return $this->primary->write($path, $contents);
    }
    public async function delete(string $path): Awaitable<void> {
        await $this->fallback->delete($path);
        await $this->primary->delete($path);
    }
}
