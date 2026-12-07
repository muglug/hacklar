namespace HackCompat\Filesystem;

use namespace HH\Lib\{C, Str};

case type StoragePaths = string | vec<string>;

/**
 * Laravel's adapters inherit these from FilesystemAdapter, which builds
 * them on the Flysystem driver. Here each adapter implements the storage
 * primitives itself, so this trait adds the shared methods on top of
 * them. Laravel reports or returns false when the driver refuses; these
 * return false or null in the same places and let other errors escape.
 * The assertions use invariants, as the testing fakes do.
 */
trait FilesystemAdapterMethods {
    require implements \Hacklar\StorageDisk;

    public async function exists(string $path): Awaitable<bool> {
        if (await $this->fileExists($path)) return true;
        return await $this->directoryExists($path);
    }

    public async function missing(string $path): Awaitable<bool> {
        return !await $this->exists($path);
    }

    public async function fileExists(string $path): Awaitable<bool> {
        return await $this->stat($path) is nonnull;
    }

    public async function fileMissing(string $path): Awaitable<bool> {
        return !await $this->fileExists($path);
    }

    public async function directoryMissing(string $path): Awaitable<bool> {
        return !await $this->directoryExists($path);
    }

    public async function size(string $path): Awaitable<int> {
        return (await $this->metadata($path))['size'];
    }

    // The Unix timestamp of the last change.
    public async function lastModified(string $path): Awaitable<int> {
        return (await $this->metadata($path))['modified'];
    }

    // Laravel returns false when the type is unknown; this returns null.
    public async function mimeType(string $path): Awaitable<?string> {
        $type = (await $this->stat($path))['type'] ?? '';
        return $type === '' ? null : $type;
    }

    // The decoded JSON document, or null when the file is missing.
    public async function json(
        string $path,
        int $flags = 0,
    ): Awaitable<?dict<arraykey, mixed>> {
        $content = await $this->read($path);
        if ($content is null) return null;
        $decoded = \json_decode($content, true, 512, $flags);
        return $decoded is dict<_, _>
            ? dict($decoded)
            : ($decoded is vec<_> ? dict($decoded) : null);
    }

    // The file's hash; options['checksum_algo'] picks the algorithm (md5
    // by default). Null when the file is missing.
    public async function checksum(
        string $path,
        dict<string, string> $options = dict[],
    ): Awaitable<?string> {
        $content = await $this->read($path);
        if ($content is null) return null;
        return \hash($options['checksum_algo'] ?? 'md5', $content) as string;
    }

    public async function prepend(
        string $path,
        string $data,
        string $separator = "\n",
    ): Awaitable<bool> {
        $existing = await $this->read($path);
        await $this->write(
            $path,
            $existing is null ? $data : $data.$separator.$existing,
        );
        return true;
    }

    public async function append(
        string $path,
        string $data,
        string $separator = "\n",
    ): Awaitable<bool> {
        $existing = await $this->read($path);
        await $this->write(
            $path,
            $existing is null ? $data : $existing.$separator.$data,
        );
        return true;
    }

    // False when the source file is missing.
    public async function copy(string $from, string $to): Awaitable<bool> {
        $content = await $this->read($from);
        if ($content is null) return false;
        await $this->write($to, $content);
        return true;
    }

    public async function move(string $from, string $to): Awaitable<bool> {
        if (!await $this->copy($from, $to)) return false;
        if ($from !== $to) await $this->delete($from);
        return true;
    }

    public function allFiles(
        ?string $directory = null,
    ): Awaitable<vec<string>> {
        return $this->files($directory ?? '', true);
    }

    public function allDirectories(
        ?string $directory = null,
    ): Awaitable<vec<string>> {
        return $this->directories($directory ?? '', true);
    }

    public async function assertExists(
        StoragePaths $path,
        ?string $content = null,
    ): Awaitable<this> {
        foreach ($path is string ? vec[$path] : $path as $one) {
            invariant(
                await $this->exists($one),
                'Unable to find a file or directory at path [%s].',
                $one,
            );
            if ($content is nonnull) {
                $actual = await $this->read($one);
                invariant(
                    $actual === $content,
                    'File or directory [%s] was found, but content [%s] does not match [%s].',
                    $one,
                    $actual ?? '',
                    $content,
                );
            }
        }
        return $this;
    }

    public async function assertMissing(StoragePaths $path): Awaitable<this> {
        foreach ($path is string ? vec[$path] : $path as $one)
            invariant(
                !await $this->exists($one),
                'Found unexpected file or directory at path [%s].',
                $one,
            );
        return $this;
    }

    public async function assertCount(
        string $path,
        int $count,
        bool $recursive = false,
    ): Awaitable<this> {
        $actual = C\count(await $this->files($path, $recursive));
        invariant(
            $actual === $count,
            'Expected [%d] files at [%s], but found [%d].',
            $count,
            $path,
            $actual,
        );
        return $this;
    }

    public async function assertDirectoryEmpty(string $path): Awaitable<this> {
        invariant(
            C\is_empty(await $this->allFiles($path)),
            'Directory [%s] is not empty.',
            $path,
        );
        return $this;
    }

    public async function assertEmpty(): Awaitable<this> {
        invariant(C\is_empty(await $this->allFiles()), 'Disk is not empty.');
        return $this;
    }

    private async function metadata(
        string $path,
    ): Awaitable<\Hacklar\FileMetadata> {
        $metadata = await $this->stat($path);
        if ($metadata is null)
            throw new \Hacklar\StoragePathError(
                Str\format(
                    'Unable to retrieve the metadata for file at [%s].',
                    $path,
                ),
            );
        return $metadata;
    }
}
