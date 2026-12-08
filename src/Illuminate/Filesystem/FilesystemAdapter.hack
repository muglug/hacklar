namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Regex, Str};

use type HackCompat\Filesystem\StoragePaths;

/**
 * Laravel's Illuminate\Filesystem\FilesystemAdapter, which builds a disk's
 * methods on a Flysystem driver. There is no Flysystem here: each adapter
 * implements the storage primitives of the Filesystem contract itself, and
 * this base class adds the shared methods on top of them. Laravel reports
 * or returns false when the driver refuses; these return false or null in
 * the same places and let other errors escape. The assertions use
 * invariants, as the testing fakes do. Left out: Macroable, the Flysystem
 * accessors (getDriver, getAdapter, getConfig), per-file visibility, and
 * putFile/putFileAs and serve(), which take Laravel's File and the
 * temporary URL routes.
 */
abstract class FilesystemAdapter
    implements \Illuminate\Contracts\Filesystem\Filesystem {
    use \Illuminate\Support\Traits\Conditionable;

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

    // Laravel streams the file; this reads it into the response body.
    // Missing files are a 404.
    public async function response(
        string $path,
        ?string $name = null,
        dict<string, string> $headers = dict[],
        string $disposition = 'inline',
    ): Awaitable<\Illuminate\Http\Response> {
        $content = await $this->read($path);
        if ($content is null)
            throw new \Hacklar\HttpError(404, 'File not found');
        if (!C\contains_key($headers, 'Content-Type'))
            $headers['Content-Type'] =
                (await $this->mimeType($path)) ?? 'application/octet-stream';
        if (!C\contains_key($headers, 'Content-Length'))
            $headers['Content-Length'] = (string)Str\length($content);
        if (!C\contains_key($headers, 'Content-Disposition')) {
            $filename = $name ?? \basename($path);
            $fallback = $this->fallbackName($filename);
            $value = $disposition.'; filename="'.$fallback.'"';
            if ($fallback !== $filename)
                $value .= "; filename*=utf-8''".\rawurlencode($filename);
            $headers['Content-Disposition'] = $value;
        }
        return new \Illuminate\Http\Response($content, 200, $headers);
    }

    public function download(
        string $path,
        ?string $name = null,
        dict<string, string> $headers = dict[],
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->response($path, $name, $headers, 'attachment');
    }

    // An ASCII name for clients that ignore filename*. Laravel
    // transliterates; this drops other characters, quotes and percent signs.
    protected function fallbackName(string $name): string {
        $ascii = Regex\replace($name, re'/[^\x20-\x7e]|["%\\\\]/', '');
        return $ascii === '' ? 'download' : $ascii;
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
