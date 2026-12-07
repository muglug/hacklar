namespace Illuminate\Filesystem;

use namespace HH\Lib\{File, IO, Vec};
final class ReadThroughFilesystemAdapter implements \Hacklar\StorageDisk {
    public function __construct(
        private \Hacklar\ConditionalDisk $primary,
        private \Hacklar\StorageDisk $fallback,
        private \Hacklar\Promotion $promotion,
        private \Illuminate\Log\Logger $logger,
    ) {}
    public async function read(string $key): Awaitable<?string> {
        $value = await $this->primary->read($key);
        if ($value is nonnull) return $value;
        $value = await $this->fallback->read($key);
        if (
            $value is nonnull && $this->promotion !== \Hacklar\Promotion::NEVER
        ) {
            try {
                await $this->primary->writeMissing($key, $value);
            } catch (\Throwable $error) {
                if ($this->promotion === \Hacklar\Promotion::REQUIRED)
                    throw $error;
                $this->logger->log(
                    \Hacklar\LogLevel::WARNING,
                    'Storage promotion failed',
                    dict['key' => $key, 'error' => $error->getMessage()],
                );
            }
        }
        return $value;
    }
    public async function sourceDisk(
        string $key,
    ): Awaitable<\Hacklar\StorageDisk> {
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
    public async function directoryExists(string $key): Awaitable<bool> {
        if (await $this->primary->directoryExists($key)) return true;
        return await $this->fallback->directoryExists($key);
    }
    public async function deleteDirectory(string $key): Awaitable<void> {
        await $this->fallback->deleteDirectory($key);
        await $this->primary->deleteDirectory($key);
    }
    public async function readStream(
        string $key,
    ): Awaitable<?IO\CloseableReadHandle> {
        $primary = await $this->primary->readStream($key);
        if ($primary is nonnull) return $primary;
        $source = await $this->fallback->readStream($key);
        if ($source is null || $this->promotion === \Hacklar\Promotion::NEVER)
            return $source;

        using $source->closeWhenDisposed();
        using $temporary = File\temporary_file('lara-promote-');
        $local = $temporary->getHandle();
        await \Hacklar\FileTransfer::pipe($source, $local);
        $local->seek(0);
        try {
            await $this->primary->writeMissingStream($key, $local);
        } catch (\Throwable $error) {
            if ($this->promotion === \Hacklar\Promotion::REQUIRED) throw $error;
            $this->logger->log(
                \Hacklar\LogLevel::WARNING,
                'Storage promotion failed',
                dict['key' => $key, 'error' => $error->getMessage()],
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
    public function write(string $key, string $contents): Awaitable<void> {
        return $this->primary->write($key, $contents);
    }
    public async function delete(string $key): Awaitable<void> {
        await $this->fallback->delete($key);
        await $this->primary->delete($key);
    }
}
