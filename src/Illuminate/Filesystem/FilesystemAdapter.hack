namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Regex, Str};

use type HackCompat\Filesystem\{
    DiskReference,
    FileSource,
    StorageOptions,
    StoragePaths,
    TemporaryUploadUrl,
};

// Laravel's buildTemporaryUrlsUsing() callback: path, expiration, options.
type TemporaryUrlBuilder = (function(
    string,
    \DateTimeInterface,
    dict<string, mixed>,
): string);

// Laravel's buildTemporaryUploadUrlsUsing() callback.
type TemporaryUploadUrlBuilder = (function(
    string,
    \DateTimeInterface,
    dict<string, mixed>,
): TemporaryUploadUrl);

// Laravel's serveUsing() callback: request, path, headers.
type FileServer = (function(
    \Illuminate\Http\Request,
    string,
    dict<string, string>,
): Awaitable<\Illuminate\Http\Response>);

/**
 * Laravel's Illuminate\Filesystem\FilesystemAdapter, which builds a disk's
 * methods on a Flysystem driver. There is no Flysystem here: each adapter
 * implements the storage primitives of the Filesystem contract itself, and
 * this base class adds the shared methods on top of them. Laravel reports
 * or returns false when the driver refuses; these return false or null in
 * the same places and let other errors escape. The assertions use
 * invariants, as the testing fakes do. The constructor takes only the
 * disk config (Laravel's also takes the Flysystem operator and adapter);
 * the throw, report, url, prefix and visibility settings mean what they
 * mean in Laravel. Visibility is per disk, not per file: getVisibility()
 * reports the configured one and setVisibility() fails for the other.
 * Laravel's File class is not ported, so putFile() and putFileAs() take an
 * UploadedFile or a local path. Left out: Macroable and the Flysystem
 * accessors (getDriver, getAdapter).
 */
abstract class FilesystemAdapter
    implements \Illuminate\Contracts\Filesystem\Filesystem {
    use \Illuminate\Support\Traits\Conditionable;

    private ?TemporaryUrlBuilder $temporaryUrlCallback = null;
    private ?TemporaryUploadUrlBuilder $temporaryUploadUrlCallback = null;
    private ?FileServer $serveCallback = null;

    public function __construct(
        protected dict<string, mixed> $config = dict[],
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConfig(): dict<string, mixed> {
        return $this->config;
    }

    private function configString(string $key): ?string {
        $value = $this->config[$key] ?? null;
        return $value is string ? $value : null;
    }

    // The full path of the file: the configured root and prefix joined to
    // the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function path(string $path): string {
        $prefix = Str\trim_right($this->configString('root') ?? '', '/');
        $extra = $this->configString('prefix');
        if ($extra is nonnull && $extra !== '')
            $prefix = ($prefix === '' ? '' : $prefix.'/').Str\trim($extra, '/');
        $path = Str\trim_left($path, '/');
        return $prefix === '' ? $path : $prefix.'/'.$path;
    }

    // The file's contents. Missing files are null, or an exception when
    // the disk is configured to throw.
    public async function get(string $path): Awaitable<?string> {
        try {
            $contents = await $this->read($path);
            if ($contents is null)
                throw new \Hacklar\StoragePathError(
                    'Unable to read file from location: '.
                    Str\trim_left($path, '/').
                    '.',
                );
            return $contents;
        } catch (\Hacklar\StoragePathError $e) {
            if ($this->throwsExceptions()) throw $e;
            $this->report($e);
            return null;
        }
    }

    // Writes the contents (or an uploaded file) to the path. The options
    // are a visibility or Laravel's options array; visibility is checked
    // against the disk's.
    public async function put(
        string $path,
        FileSource $contents,
        StorageOptions $options = dict[],
    ): Awaitable<bool> {
        $options =
            $options is string ? dict['visibility' => $options] : $options;
        if ($contents is \Illuminate\Http\UploadedFile)
            return (await $this->putFile($path, $contents, $options))
                is nonnull;
        try {
            $visibility = $options['visibility'] ?? null;
            if (
                $visibility is string &&
                !$this->setVisibility($path, $visibility)
            )
                return false;
            await $this->write($path, $contents);
        } catch (\Hacklar\StoragePathError $e) {
            if ($this->throwsExceptions()) throw $e;
            $this->report($e);
            return false;
        }
        return true;
    }

    // Stores the file under a random name in the directory; the stored
    // path, or null when the write fails.
    public function putFile(
        string $path,
        FileSource $file,
        StorageOptions $options = dict[],
    ): Awaitable<?string> {
        $file = $file is string
            ? new \Illuminate\Http\UploadedFile(
                $file,
                \basename($file),
                null,
                null,
                true,
            )
            : $file;
        return $this->putFileAs($path, $file, $file->hashName(), $options);
    }

    // Stores the file at path/name; the stored path, or null when the
    // write fails.
    public async function putFileAs(
        string $path,
        FileSource $file,
        string $name,
        StorageOptions $options = dict[],
    ): Awaitable<?string> {
        $source = $file is string ? $file : $file->path();
        $path = Str\trim($path.'/'.$name, '/');
        $contents = \file_get_contents($source);
        if (!($contents is string)) return null;
        return await $this->put($path, $contents, $options) ? $path : null;
    }

    // The disk's configured visibility: per-file visibility is not stored.
    public function getVisibility(string $path): string {
        return $this->configString('visibility') === self::VISIBILITY_PUBLIC
            ? self::VISIBILITY_PUBLIC
            : self::VISIBILITY_PRIVATE;
    }

    // Succeeds when the visibility is the disk's; files cannot differ.
    public function setVisibility(string $path, string $visibility): bool {
        $visibility = $this->parseVisibility($visibility);
        if ($visibility === $this->getVisibility($path)) return true;
        $error = new \Hacklar\StoragePathError(
            'Unable to set visibility for file '.$path.'.',
        );
        if ($this->throwsExceptions()) throw $error;
        $this->report($error);
        return false;
    }

    protected function parseVisibility(?string $visibility): ?string {
        if ($visibility is null) return null;
        if (
            $visibility === self::VISIBILITY_PUBLIC ||
            $visibility === self::VISIBILITY_PRIVATE
        )
            return $visibility;
        throw new \InvalidArgumentException(
            'Unknown visibility: '.$visibility.'.',
        );
    }

    // Copies a file to another disk (a disk or a disk name), streaming it.
    public async function copyToDisk(
        DiskReference $disk,
        string $from,
        ?string $to = null,
        StorageOptions $options = dict[],
    ): Awaitable<bool> {
        $options =
            $options is string ? dict['visibility' => $options] : $options;
        $destination = $disk is string
            ? \Illuminate\Container\Container::getInstance()
                ->make<\Illuminate\Contracts\Filesystem\Factory>()
                ->disk($disk)
            : $disk;
        if ($destination === $this && ($to ?? $from) === $from)
            throw new \InvalidArgumentException(
                'Cannot copy a file to the same disk and path.',
            );
        $visibility = $options['visibility'] ?? null;
        if (
            $visibility is string &&
            $destination is FilesystemAdapter &&
            !$destination->setVisibility($to ?? $from, $visibility)
        )
            return false;
        $stream = await $this->readStream($from);
        if ($stream is null) return false;
        using ($stream->closeWhenDisposed()) {
            await $destination->writeStream($to ?? $from, $stream);
        }
        return true;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function moveToDisk(
        DiskReference $disk,
        string $from,
        ?string $to = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        StorageOptions $options = dict[],
    ): Awaitable<bool> {
        if (!await $this->copyToDisk($disk, $from, $to, $options)) return false;
        await $this->delete($from);
        return true;
    }

    // The file as an image, read when the image first needs its bytes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function image(string $path): \Illuminate\Image\Image {
        return new \Illuminate\Image\Image(
            () ==> \HH\Asio\join($this->get($path)) ?? '',
        );
    }

    public function url(string $path): string {
        $prefix = $this->configString('prefix');
        if ($prefix is nonnull) $path = $this->concatPathToUrl($prefix, $path);
        if ($this is LocalFilesystemAdapter) return $this->getLocalUrl($path);
        throw new \RuntimeException(
            'This driver does not support retrieving URLs.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getFtpUrl(string $path): string {
        $url = $this->configString('url');
        return $url is nonnull ? $this->concatPathToUrl($url, $path) : $path;
    }

    protected function getLocalUrl(string $path): string {
        $url = $this->configString('url');
        if ($url is nonnull) return $this->concatPathToUrl($url, $path);
        $path = '/storage/'.$path;
        if (Str\contains($path, '/storage/public/'))
            return
                \Illuminate\Support\Str::replaceFirst('/public/', '/', $path);
        return $path;
    }

    protected function concatPathToUrl(string $url, string $path): string {
        return Str\trim_right($url, '/').'/'.Str\trim_left($path, '/');
    }

    // Laravel's takes a PSR-7 URI; this replaces the scheme, host and port
    // of a URI string with the base URL's.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function replaceBaseUrl(string $uri, string $url): string {
        $port = \parse_url($url, \PHP_URL_PORT);
        $path = \parse_url($uri, \PHP_URL_PATH);
        $query = \parse_url($uri, \PHP_URL_QUERY);
        $fragment = \parse_url($uri, \PHP_URL_FRAGMENT);
        return (\parse_url($url, \PHP_URL_SCHEME) as string).
            '://'.
            (\parse_url($url, \PHP_URL_HOST) as string).
            ($port is int ? ':'.$port : '').
            ($path is string ? $path : '').
            ($query is string ? '?'.$query : '').
            ($fragment is string ? '#'.$fragment : '');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function providesTemporaryUrls(): bool {
        return $this->temporaryUrlCallback is nonnull;
    }

    public async function temporaryUrl(
        string $path,
        \DateTimeInterface $expiration,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $options = dict[],
    ): Awaitable<string> {
        $callback = $this->temporaryUrlCallback;
        if ($callback is nonnull)
            return $callback($path, $expiration, $options);
        throw new \RuntimeException(
            'This driver does not support creating temporary URLs.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function providesTemporaryUploadUrls(): bool {
        return $this->temporaryUploadUrlCallback is nonnull;
    }

    public async function temporaryUploadUrl(
        string $path,
        \DateTimeInterface $expiration,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $options = dict[],
    ): Awaitable<TemporaryUploadUrl> {
        $callback = $this->temporaryUploadUrlCallback;
        if ($callback is nonnull)
            return $callback($path, $expiration, $options);
        throw new \RuntimeException(
            'This driver does not support creating temporary upload URLs.',
        );
    }

    // Laravel binds the callback to the adapter; a Hack closure captures
    // what it needs instead.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function buildTemporaryUrlsUsing(
        TemporaryUrlBuilder $callback,
    ): void {
        $this->temporaryUrlCallback = $callback;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function buildTemporaryUploadUrlsUsing(
        TemporaryUploadUrlBuilder $callback,
    ): void {
        $this->temporaryUploadUrlCallback = $callback;
    }

    // The response for a signed local file URL.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function serve(
        \Illuminate\Http\Request $request,
        string $path,
        ?string $name = null,
        dict<string, string> $headers = dict[],
    ): Awaitable<\Illuminate\Http\Response> {
        $callback = $this->serveCallback;
        return $callback is nonnull
            ? $callback($request, $path, $headers)
            : $this->response($path, $name, $headers);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function serveUsing(FileServer $callback): void {
        $this->serveCallback = $callback;
    }

    protected function throwsExceptions(): bool {
        return ($this->config['throw'] ?? false) === true;
    }

    protected function shouldReport(): bool {
        return ($this->config['report'] ?? false) === true;
    }

    // Laravel's handler reports without a request; Hack's takes one, so a
    // blank request is passed.
    protected function report(\Throwable $exception): void {
        if (
            $this->shouldReport() &&
            \Illuminate\Container\Container::getInstance()
                ->bound<\Illuminate\Foundation\Exceptions\Handler>()
        )
            \Illuminate\Support\Facades\Exceptions::report(
                \Illuminate\Http\Request::create('/'),
                $exception,
            );
    }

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
        string $separator = \PHP_EOL,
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
        string $separator = \PHP_EOL,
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
