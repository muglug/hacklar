namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, File, IO, Regex, Str, Vec};
final class LocalFilesystemAdapter
    extends FilesystemAdapter
    implements \Hacklar\ConditionalDisk {

    // The directory keys are stored under: the root, and the configured
    // prefix below it, as Laravel's PathPrefixedAdapter applies it.
    private string $base;

    // Laravel's local driver is built from the disk config; here the root
    // is given and the rest of the config (url, prefix, throw, report,
    // visibility) follows it.
    public function __construct(
        string $root,
        dict<string, mixed> $config = dict[],
    ) {
        invariant(\is_dir($root), 'Storage root must exist');
        $config['root'] = $root;
        parent::__construct($config);
        $prefix = $config['prefix'] ?? null;
        $prefix = $prefix is string ? Str\trim($prefix, '/') : '';
        invariant(
            $prefix === '' || self::validKey($prefix),
            'Invalid storage prefix',
        );
        $this->base = $prefix === '' ? $root : $root.'/'.$prefix;
        if (!\is_dir($this->base))
            invariant(
                \mkdir($this->base, 0755, true) || \is_dir($this->base),
                'Cannot create storage directory',
            );
    }
    private static function validSegment(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z0-9][A-Za-z0-9_.-]{0,190}$/D');
    }
    public static function validKey(string $key): bool {
        if (Str\length($key) > 1024) return false;
        foreach (Str\split($key, '/') as $part)
            if (!self::validSegment($part)) return false;
        return true;
    }
    // Laravel normalizes a leading slash away; the rest of the key must be
    // plain segments.
    private function location(string $path, bool $create = false): string {
        $path = Str\trim_left($path, '/');
        invariant(self::validKey($path), 'Invalid storage key');
        $parts = Str\split($path, '/');
        $directory = $this->base;
        foreach (Vec\take($parts, C\count($parts) - 1) as $part) {
            $directory .= '/'.$part;
            if (\is_link($directory))
                throw
                    new \Hacklar\StoragePathError('Invalid storage directory');
            if ($create && !\is_dir($directory))
                invariant(
                    \mkdir($directory, 0700) || \is_dir($directory),
                    'Cannot create storage directory',
                );
        }
        return $directory.'/'.C\lastx($parts);
    }
    // The full path of a stored file; keys that leave the root are
    // rejected.
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function path(string $path): string {
        return $this->location($path);
    }

    // A synchronous write, for callers outside async code (maintenance
    // mode).
    public function writeNow(string $path, string $contents): void {
        $this->writeBytes($path, $contents, false);
    }
    public async function writeMissing(
        string $key,
        string $contents,
    ): Awaitable<void> {
        $this->writeBytes($key, $contents, true);
    }
    private function writeBytes(
        string $key,
        string $contents,
        bool $onlyMissing,
    ): void {
        $this->publish($key, $onlyMissing, $temp ==> {
            invariant(
                \file_put_contents($temp, $contents) === Str\length($contents),
                'Incomplete write',
            );
        });
    }
    public function transferTo(
        string $source,
        \Illuminate\Filesystem\LocalFilesystemAdapter $target,
        string $destination,
        bool $move,
    ): void {
        $from = $this->location($source);
        invariant(!\is_link($from) && \is_file($from), 'Source file missing');
        $to = $target->location($destination, true);
        if (\realpath($from) === \realpath($to)) return;
        if ($move && \spl_object_hash($this) === \spl_object_hash($target)) {
            invariant(\rename($from, $to), 'Cannot move storage file');
            return;
        }
        $target->publish($destination, false, $temp ==> {
            invariant(\copy($from, $temp), 'Cannot copy storage file');
        });
        if ($move) invariant(\unlink($from), 'Cannot remove source file');
    }
    private function publish(
        string $key,
        bool $onlyMissing,
        (function(string): void) $write,
    ): void {
        $path = $this->location($key, true);
        $temp = self::stage($path);
        try {
            $write($temp);
            self::install($temp, $path, $onlyMissing);
        } finally {
            if (\file_exists($temp)) \unlink($temp);
        }
    }
    private static function stage(string $path): string {
        $directory = \dirname($path);
        $temp = \tempnam($directory, '.lara-');
        invariant(
            $temp is string &&
                \realpath(\dirname($temp)) === \realpath($directory),
            'Cannot allocate storage file',
        );
        return $temp;
    }
    private static function install(
        string $temp,
        string $path,
        bool $onlyMissing,
    ): void {
        if ($onlyMissing) {
            if (!\file_exists($path) && !\is_link($path))
                invariant(
                    \link($temp, $path) || \file_exists($path),
                    'Cannot promote file',
                );
        } else invariant(\rename($temp, $path), 'Cannot publish file');
    }

    public async function readStream(
        string $path,
    ): Awaitable<?IO\CloseableReadHandle> {
        $location = $this->location($path);
        if (\is_link($location) || !\is_file($location)) return null;
        return File\open_read_only($location);
    }
    public async function writeStream(
        string $path,
        IO\ReadHandle $resource,
        ?int $limit = null,
    ): Awaitable<bool> {
        await $this->publishStream($path, $resource, $limit, false);
        return true;
    }
    public function writeMissingStream(
        string $key,
        IO\ReadHandle $source,
    ): Awaitable<void> {
        return $this->publishStream($key, $source, null, true);
    }
    private async function publishStream(
        string $key,
        IO\ReadHandle $source,
        ?int $limit,
        bool $onlyMissing,
    ): Awaitable<void> {
        $path = $this->location($key, true);
        $temp = self::stage($path);
        try {
            {
                $handle = File\open_write_only($temp, File\WriteMode::TRUNCATE);
                using ($handle->closeWhenDisposed()) {
                    await \Hacklar\FileTransfer::pipe($source, $handle, $limit);
                }
            }
            self::install($temp, $path, $onlyMissing);
        } finally {
            if (\file_exists($temp)) \unlink($temp);
        }
    }
    public async function read(string $location): Awaitable<?string> {
        return $this->readNow($location);
    }
    public async function write(
        string $location,
        string $contents,
    ): Awaitable<void> {
        $this->writeNow($location, $contents);
    }
    public async function delete(string $paths): Awaitable<bool> {
        $path = $this->location($paths);
        if (\is_file($path) || \is_link($path))
            invariant(\unlink($path), 'Cannot delete file');
        return true;
    }
    public async function stat(string $key): Awaitable<?\Hacklar\FileMetadata> {
        $path = $this->location($key);
        if (\is_link($path) || !\is_file($path)) return null;
        $mime = \finfo_open(\FILEINFO_MIME_TYPE) as resource;
        try {
            return shape(
                'size' => \filesize($path) as int,
                'modified' => \filemtime($path) as int,
                'type' => \finfo_file($mime, $path),
            );
        } finally {
            \finfo_close($mime);
        }
    }
    public async function files(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        list($files, $_) = $this->entries($directory ?? '', $recursive);
        return $files;
    }
    public async function directories(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        list($_, $dirs) = $this->entries($directory ?? '', $recursive);
        return $dirs;
    }
    private function entries(
        string $directory,
        bool $recursive,
    ): (vec<string>, vec<string>) {
        $files = vec[];
        $folders = vec[];
        $dirs = vec[$directory];
        for ($i = 0; $i < C\count($dirs); $i++) {
            $dir = $dirs[$i];
            $path = $dir === '' ? $this->base : $this->location($dir);
            if (\is_link($path) || !\is_dir($path)) continue;
            foreach (self::names($path) as $entry) {
                if (!self::validSegment($entry))
                    continue;
                $key = $dir === '' ? $entry : $dir.'/'.$entry;
                $item = $path.'/'.$entry;
                if (\is_link($item)) continue;
                if (\is_file($item)) $files[] = $key;
                else if (\is_dir($item)) {
                    $folders[] = $key;
                    if ($recursive) $dirs[] = $key;
                }
            }
        }
        return tuple(Vec\sort($files), Vec\sort($folders));
    }
    private static function names(string $path): vec<string> {
        $entries = \scandir($path);
        invariant($entries is vec<_>, 'Cannot list storage directory');
        return Vec\map(
            Vec\filter($entries, $name ==> $name !== '.' && $name !== '..'),
            $name ==> $name as string,
        );
    }
    public async function makeDirectory(string $path): Awaitable<bool> {
        $location = $this->location($path, true);
        invariant(!\is_link($location), 'Invalid storage directory');
        if (!\is_dir($location))
            invariant(
                \mkdir($location, 0700) || \is_dir($location),
                'Cannot create storage directory',
            );
        return true;
    }
    public async function directoryExists(string $path): Awaitable<bool> {
        $location = $this->location($path);
        return !\is_link($location) && \is_dir($location);
    }
    public async function deleteDirectory(string $directory): Awaitable<bool> {
        $path = $this->location($directory);
        if (\is_link($path) || !\is_dir($path)) return true;
        self::removeTree($path);
        return true;
    }
    private static function removeTree(string $path): void {
        foreach (self::names($path) as $entry) {
            $item = $path.'/'.$entry;
            if (!\is_link($item) && \is_dir($item)) self::removeTree($item);
            else
                invariant(
                    \unlink($item),
                    'Cannot remove item in storage directory',
                );
        }
        invariant(\rmdir($path), 'Cannot remove storage directory');
    }
    // A synchronous read, for callers outside async code (maintenance
    // mode). Null when the file is missing.
    public function readNow(string $path): ?string {
        $location = $this->location($path);
        if (!\is_file($location) || \is_link($location)) return null;
        return \file_get_contents($location) as string;
    }
}
