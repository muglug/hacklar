namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Contracts\Filesystem\FileNotFoundException;

// Laravel's string|array $paths for delete().
case type FilesystemPaths = string | vec<string>;

// Laravel's array|string $search and $replace for replaceInFile().
case type FilesystemSearch = string | vec<string>;

// Laravel's array|string|int $depth: Symfony Finder depth tests such as 0,
// '> 1' or '< 3', or a list of them; an empty list is any depth.
case type FilesystemDepth = int | string | vec<arraykey>;

// chmod()'s mixed result: whether setting the mode worked, or the mode.
case type FilesystemChmodResult = bool | string;

/**
 * Laravel's Illuminate\Filesystem\Filesystem, the local file helper.
 *
 * Where Laravel returns a PHP builtin's false on failure (put, append,
 * prepend, hash, type, mimeType, size, lastModified, glob), these return
 * null, as Hack has no int|false. Macroable is not ported (no runtime
 * magic); Conditionable is.
 *
 * Left out: getRequire and requireOnce, which execute PHP files (HHVM
 * cannot require a file that is not in the repo under RepoAuthoritative
 * mode, and its files declare rather than return values); and
 * guessExtension, which needs Symfony Mime's extension table.
 *
 * Laravel's Symfony Finder calls (files, allFiles, directories,
 * allDirectories, isEmptyDirectory) are a directory walk that keeps
 * Finder's behaviour: results sorted by path (strcmp of the real path),
 * dot files and directories skipped unless asked for, VCS directories
 * (.git, .svn and the like) always skipped, symlinked directories listed
 * but not descended, Finder's depth tests, and an
 * InvalidArgumentException for a missing directory. files() returns
 * \SplFileInfo, without Symfony's relative-path accessors. lines() returns
 * a LazyCollection that reads the file a line at a time.
 * relativeLink() computes the relative target as Symfony Filesystem's
 * makePathRelative does, for Unix paths. HHVM has no xxh128, so
 * hasSameHash compares sha256 hashes. HHVM cannot run a phar, so every
 * phar:// path is a dangerous stream wrapper. Windows branches are left
 * out.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's Filesystem is extended, as by test doubles. */
class Filesystem {
    use \Illuminate\Support\Traits\Conditionable;

    // Symfony Finder's ignoreVCS(true) directory names.
    const vec<string> VCS_DIRECTORIES = vec[
        '.svn',
        '_svn',
        'CVS',
        '_darcs',
        '.arch-params',
        '.monotone',
        '.bzr',
        '.git',
        '.hg',
    ];

    // Determine if a file or directory exists.
    public function exists(string $path): bool {
        if ($this->hasDangerousStreamWrapper($path)) {
            return false;
        }

        return \file_exists($path);
    }

    // Determine if a file or directory is missing.
    public function missing(string $path): bool {
        return !$this->exists($path);
    }

    // Get the contents of a file.
    public function get(string $path, bool $lock = false): string {
        if ($this->isFile($path)) {
            return $lock
                ? $this->sharedGet($path)
                : \file_get_contents($path) as string;
        }

        throw
            new FileNotFoundException('File does not exist at path '.$path.'.');
    }

    // Get the contents of a file as decoded JSON (dicts and vecs), or null
    // when it is not valid JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function json(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $lock = false,
    ): mixed {
        return \json_decode(
            $this->get($path, $lock),
            true,
            512,
            $flags | \JSON_FB_HACK_ARRAYS,
        );
    }

    // Get contents of a file with shared access.
    public function sharedGet(string $path): string {
        $contents = '';

        $handle = \fopen($path, 'rb');

        if ($handle is resource) {
            try {
                $wouldBlock = false;
                if (
                    \flock(
                        $handle,
                        \LOCK_SH,
                        /* HAKANA_IGNORE[UnusedInoutAssignment] A blocking lock. */
                        inout $wouldBlock,
                    )
                ) {
                    \clearstatcache();

                    $read = \stream_get_contents($handle);
                    $contents = $read is string ? $read : '';

                    \flock(
                        $handle,
                        \LOCK_UN,
                        /* HAKANA_IGNORE[UnusedInoutAssignment] Unlocking. */
                        inout $wouldBlock,
                    );
                }
            } finally {
                \fclose($handle);
            }
        }

        return $contents;
    }

    // Get the contents of a file one line at a time, without the line
    // endings; a trailing newline gives a last empty line.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function lines(
        string $path,
    ): \Illuminate\Support\LazyCollection<int, string> {
        if (!$this->isFile($path)) {
            throw new FileNotFoundException(
                'File does not exist at path '.$path.'.',
            );
        }

        return new \Illuminate\Support\LazyCollection((): \Generator<
            int,
            string,
            void,
        > ==> {
            $handle = \fopen($path, 'r');
            invariant($handle is resource, 'Failed to open %s', $path);
            try {
                // SplFileObject's DROP_NEW_LINE drops "\n" and "\r\n"; it
                // reads a last empty line after a final newline.
                $last = true;
                while (true) {
                    $line = \fgets($handle);
                    if (!($line is string)) break;
                    if (!Str\ends_with($line, "\n")) {
                        $last = false;
                        yield $line;
                        break;
                    }
                    yield Str\strip_suffix(Str\strip_suffix($line, "\n"), "\r");
                }
                if ($last) yield '';
            } finally {
                \fclose($handle);
            }
        });
    }

    // Get the hash of the file at the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hash(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $algorithm = 'md5',
    ): ?string {
        $hash = \hash_file($algorithm, $path);
        return $hash is string ? $hash : null;
    }

    // Write the contents of a file.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the bytes written. */
    public function put(
        string $path,
        string $contents,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $lock = false,
    ): ?int {
        $written = \file_put_contents($path, $contents, $lock ? \LOCK_EX : 0);
        return $written is int ? $written : null;
    }

    // Write the contents of a file, replacing it atomically if it already
    // exists.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replace(
        string $path,
        string $content,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $mode = null,
    ): void {
        // If the path already exists and is a symlink, get the real path...
        \clearstatcache();

        $real = \realpath($path);
        $path = $real is string && $real !== '' ? $real : $path;

        $tempPath = \tempnam(\dirname($path), \basename($path)) as string;

        // Fix permissions of tempPath because `tempnam()` creates it with
        // permissions set to 0600...
        if ($mode is nonnull) {
            \chmod($tempPath, $mode);
        } else {
            $umask = \umask();
            \chmod($tempPath, 0777 - $umask);
        }

        \file_put_contents($tempPath, $content);

        \rename($tempPath, $path);
    }

    // Replace a given string within a given file. As PHP's str_replace,
    // each search string is replaced in turn, and a list of searches with
    // a shorter list of replacements replaces the rest with ''.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceInFile(
        FilesystemSearch $search,
        FilesystemSearch $replace,
        string $path,
    ): void {
        $contents = \file_get_contents($path) as string;
        if ($search is string) {
            if (!($replace is string)) {
                throw new \TypeError(
                    'str_replace(): Argument #2 ($replace) must be of type string when argument #1 ($search) is a string',
                );
            }
            $contents = Str\replace($contents, $search, $replace);
        } else {
            foreach ($search as $index => $needle) {
                $with =
                    $replace is string ? $replace : ($replace[$index] ?? '');
                if ($needle !== '') {
                    $contents = Str\replace($contents, $needle, $with);
                }
            }
        }
        \file_put_contents($path, $contents);
    }

    // Prepend to a file.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the bytes written. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prepend(string $path, string $data): int {
        $written = $this->exists($path)
            ? $this->put($path, $data.$this->get($path))
            : $this->put($path, $data);
        if ($written is null) {
            throw new \ErrorException(
                'file_put_contents('.$path.'): Failed to open stream',
            );
        }
        return $written;
    }

    // Append to a file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function append(
        string $path,
        string $data,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $lock = false,
    ): int {
        $written = \file_put_contents(
            $path,
            $data,
            \FILE_APPEND | ($lock ? \LOCK_EX : 0),
        );
        if (!($written is int)) {
            throw new \ErrorException(
                'file_put_contents('.$path.'): Failed to open stream',
            );
        }
        return $written;
    }

    // Get or set UNIX mode of a file or directory: setting returns whether
    // it worked, getting returns the mode as four octal digits.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chmod(
        string $path,
        ?int $mode = null,
    ): FilesystemChmodResult {
        if ($mode is nonnull && $mode !== 0) {
            return \chmod($path, $mode);
        }

        return Str\slice(Str\format('%o', \fileperms($path) as int), -4);
    }

    // Delete the file at a given path: a path, a list of paths, or several
    // paths as arguments (Laravel's func_get_args()).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns whether every delete worked. */
    public function delete(FilesystemPaths $paths, string ...$morePaths): bool {
        $paths =
            $paths is string ? Vec\concat(vec[$paths], $morePaths) : $paths;

        $success = true;

        foreach ($paths as $path) {
            // Laravel's @unlink: a missing path fails without a warning.
            if ((\file_exists($path) || \is_link($path)) && \unlink($path)) {
                \clearstatcache();
            } else {
                $success = false;
            }
        }

        return $success;
    }

    // Move a file to a new location.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns whether it worked. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function move(string $path, string $target): bool {
        return \rename($path, $target);
    }

    // Copy a file to a new location.
    public function copy(string $path, string $target): bool {
        return \copy($path, $target);
    }

    // Create a symlink to the target file or directory.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns whether it worked. */
    public function link(string $target, string $link): bool {
        return \symlink($target, $link);
    }

    // Create a relative symlink to the target file or directory.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function relativeLink(string $target, string $link): void {
        $relativeTarget = self::makePathRelative($target, \dirname($link));

        $this->link(
            $this->isFile($target)
                ? Str\trim_right($relativeTarget, '/')
                : $relativeTarget,
            $link,
        );
    }

    // Symfony Filesystem's makePathRelative for Unix paths: the path from
    // $startPath to $endPath, ending in '/'.
    private static function makePathRelative(
        string $endPath,
        string $startPath,
    ): string {
        if (!Str\starts_with($startPath, '/')) {
            throw new \InvalidArgumentException(
                'The start path "'.$startPath.'" is not absolute.',
            );
        }
        if (!Str\starts_with($endPath, '/')) {
            throw new \InvalidArgumentException(
                'The end path "'.$endPath.'" is not absolute.',
            );
        }

        $split = (string $path): vec<string> ==> {
            $result = vec[];
            foreach (Str\split(Str\trim($path, '/'), '/') as $segment) {
                if ($segment === '..') {
                    $result = Vec\take($result, C\count($result) - 1);
                } else if ($segment !== '.' && $segment !== '') {
                    $result[] = $segment;
                }
            }
            return $result;
        };

        $startPathArr = $split($startPath);
        $endPathArr = $split($endPath);

        // Find for which directory the common path stops.
        $index = 0;
        while (
            $index < C\count($startPathArr) &&
            $index < C\count($endPathArr) &&
            $startPathArr[$index] === $endPathArr[$index]
        ) {
            $index++;
        }

        // Repeated "../" for each level need to reach the common path.
        $traverser = Str\repeat('../', C\count($startPathArr) - $index);

        $endPathRemainder = Str\join(Vec\drop($endPathArr, $index), '/');

        $relativePath =
            $traverser.($endPathRemainder !== '' ? $endPathRemainder.'/' : '');

        return $relativePath === '' ? './' : $relativePath;
    }

    // Extract the file name from a file path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function name(string $path): string {
        return \pathinfo($path, \PATHINFO_FILENAME) as string;
    }

    // Extract the trailing name component from a file path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function basename(string $path): string {
        return \pathinfo($path, \PATHINFO_BASENAME) as string;
    }

    // Extract the parent directory from a file path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dirname(string $path): string {
        return \pathinfo($path, \PATHINFO_DIRNAME) as string;
    }

    // Extract the file extension from a file path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function extension(string $path): string {
        return \pathinfo($path, \PATHINFO_EXTENSION) as string;
    }

    // Guess the file extension from the MIME type of a given file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function guessExtension(string $path): ?string {
        $type = $this->mimeType($path);
        if ($type is null) return null;
        return
            \HackCompat\Mime\MimeTypes::getDefault()->getExtensions($type)[0] ??
            null;
    }

    // Get the file type of a given file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function type(string $path): ?string {
        $type = \filetype($path);
        return $type is string ? $type : null;
    }

    // Get the MIME type of a given file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mimeType(string $path): ?string {
        $finfo = \finfo_open(\FILEINFO_MIME_TYPE);
        if (!($finfo is resource)) {
            return null;
        }
        $type = \finfo_file($finfo, $path);
        \finfo_close($finfo);
        /* HH_IGNORE[12009] finfo_file returns false on failure. */
        /* HAKANA_IGNORE[RedundantTypeComparison] finfo_file returns false on failure. */
        return $type is string ? $type : null;
    }

    // Get the file size of a given file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    // PHP warns when the file is missing and Laravel's error handler turns
    // the warning into an ErrorException; this throws the same.
    public function size(string $path): int {
        $size = \filesize($path);
        if (!($size is int)) {
            throw new \ErrorException('filesize(): stat failed for '.$path);
        }
        return $size;
    }

    // Get the file's last modification time.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function lastModified(string $path): int {
        $time = \filemtime($path);
        if (!($time is int)) {
            throw new \ErrorException('filemtime(): stat failed for '.$path);
        }
        return $time;
    }

    // Determine if the given path is a directory.
    public function isDirectory(string $directory): bool {
        return \is_dir($directory);
    }

    // Determine if the given path is a directory that does not contain any
    // other files or directories.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isEmptyDirectory(
        string $directory,
        bool $ignoreDotFiles = false,
    ): bool {
        return C\is_empty($this->find($directory, $ignoreDotFiles, 0, null));
    }

    // Determine if the given path is readable.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isReadable(string $path): bool {
        return \is_readable($path);
    }

    // Determine if the given path is writable.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isWritable(string $path): bool {
        return \is_writable($path);
    }

    // Determine if two files are the same by comparing their hashes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasSameHash(string $firstFile, string $secondFile): bool {
        // Laravel's @hash_file: a missing file is a mismatch, not a warning.
        if (!\is_file($firstFile) || !\is_file($secondFile)) {
            return false;
        }
        $hash = \hash_file('sha256', $firstFile);
        $other = \hash_file('sha256', $secondFile);

        return $hash is string &&
            $hash !== '' &&
            $other is string &&
            \hash_equals($hash, $other);
    }

    // Determine if the given path is a file.
    public function isFile(string $file): bool {
        if ($this->hasDangerousStreamWrapper($file)) {
            return false;
        }

        return \is_file($file);
    }

    // Determine if the given path uses a stream wrapper that could trigger
    // PHP object deserialization. Laravel allows paths inside the running
    // phar; HHVM runs no phar, so every phar:// path is refused.
    protected function hasDangerousStreamWrapper(string $path): bool {
        return Str\starts_with_ci($path, 'phar://');
    }

    // Find path names matching a given pattern.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function glob(
        string $pattern,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
    ): vec<string> {
        $matches = \glob($pattern, $flags);
        if (!($matches is Traversable<_>)) {
            return vec[];
        }
        $paths = vec[];
        foreach ($matches as $match) {
            $paths[] = $match as string;
        }
        return $paths;
    }

    // Get an array of all files in a directory.
    public function files(
        string $directory,
        bool $hidden = false,
        FilesystemDepth $depth = 0,
    ): vec<\SplFileInfo> {
        return Vec\map(
            $this->find($directory, !$hidden, $depth, true),
            $path ==> new \SplFileInfo($path),
        );
    }

    // Get all of the files from the given directory (recursive).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function allFiles(
        string $directory,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $hidden = false,
    ): vec<\SplFileInfo> {
        return $this->files($directory, $hidden, vec[]);
    }

    // Get all of the directories within a given directory.
    public function directories(
        string $directory,
        FilesystemDepth $depth = 0,
    ): vec<string> {
        return $this->find($directory, true, $depth, false);
    }

    // Get all the directories within a given directory (recursive).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function allDirectories(string $directory): vec<string> {
        return $this->directories($directory, vec[]);
    }

    // Symfony Finder's search: the paths below $directory, sorted by
    // name, that are files (true), directories (false) or either (null).
    private function find(
        string $directory,
        bool $ignoreDotFiles,
        FilesystemDepth $depth,
        ?bool $files,
    ): vec<string> {
        if (!\is_dir($directory)) {
            throw new \InvalidArgumentException(
                'The "'.$directory.'" directory does not exist.',
            );
        }
        list($minDepth, $maxDepth) = self::depthRange($depth);
        $root = $directory === '/' ? '' : Str\trim_right($directory, '/');

        $found = vec[];
        $pending = vec[tuple($root, 0)];
        while (!C\is_empty($pending)) {
            list($current, $level) = C\lastx($pending);
            $pending = Vec\take($pending, C\count($pending) - 1);
            $listed = $current === '' ? '/' : $current;
            $listing = \is_readable($listed) ? \scandir($listed) : null;
            if (!($listing is Traversable<_>)) {
                throw new \UnexpectedValueException(
                    'Unable to read directory '.$current.'.',
                );
            }
            foreach ($listing as $entry) {
                $name = $entry as string;
                if ($name === '.' || $name === '..') {
                    continue;
                }
                if ($ignoreDotFiles && Str\starts_with($name, '.')) {
                    continue;
                }
                $path = $current.'/'.$name;
                $isDirectory = \is_dir($path);
                if ($isDirectory && C\contains(self::VCS_DIRECTORIES, $name)) {
                    continue;
                }
                if (
                    $level >= $minDepth &&
                    (
                        $files is null ||
                        ($files ? \is_file($path) : $isDirectory)
                    )
                ) {
                    $found[] = $path;
                }
                if ($isDirectory && !\is_link($path) && $level < $maxDepth) {
                    $pending[] = tuple($path, $level + 1);
                }
            }
        }

        // Finder's sortByName: strcmp of the real paths.
        $keys = dict[];
        foreach ($found as $path) {
            $real = \realpath($path);
            $keys[$path] = $real is string && $real !== '' ? $real : $path;
        }
        return Vec\sort($found, ($a, $b) ==> Str\compare($keys[$a], $keys[$b]));
    }

    // Finder's depth tests as the (minimum, maximum) depth searched.
    private static function depthRange(FilesystemDepth $depth): (int, int) {
        $levels = $depth is vec<_> ? $depth : vec[$depth];
        $minDepth = 0;
        $maxDepth = \PHP_INT_MAX;
        foreach ($levels as $level) {
            $match = Regex\first_match(
                (string)$level,
                re'/^\s*(==|!=|[<>]=?)?\s*([0-9]+)\s*$/',
            );
            if ($match is null) {
                throw new \InvalidArgumentException(
                    'Don\'t understand "'.(string)$level.'" as a number test.',
                );
            }
            $target = (int)$match[2];
            switch ($match[1]) {
                case '>':
                    $minDepth = $target + 1;
                    break;
                case '>=':
                    $minDepth = $target;
                    break;
                case '<':
                    $maxDepth = $target - 1;
                    break;
                case '<=':
                    $maxDepth = $target;
                    break;
                default:
                    $minDepth = $target;
                    $maxDepth = $target;
            }
        }
        return tuple($minDepth, $maxDepth);
    }

    // Ensure a directory exists.
    public function ensureDirectoryExists(
        string $path,
        int $mode = 0755,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $recursive = true,
    ): void {
        if (!$this->isDirectory($path)) {
            $this->makeDirectory($path, $mode, $recursive);
        }
    }

    // Create a directory.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns whether it worked. */
    public function makeDirectory(
        string $path,
        int $mode = 0755,
        bool $recursive = false,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $force = false,
    ): bool {
        // Laravel's @mkdir: an existing path fails without a warning.
        if ($force && \file_exists($path)) {
            return false;
        }

        return \mkdir($path, $mode, $recursive);
    }

    // Move a directory.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function moveDirectory(
        string $from,
        string $to,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $overwrite = false,
    ): bool {
        if (
            $overwrite &&
            $this->isDirectory($to) &&
            !$this->deleteDirectory($to)
        ) {
            return false;
        }

        // Laravel's @rename: a missing source fails without a warning.
        return \file_exists($from) && \rename($from, $to) === true;
    }

    // Copy a directory from one location to another.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function copyDirectory(
        string $directory,
        string $destination,
        ?int $options = null,
    ): bool {
        if (!$this->isDirectory($directory)) {
            return false;
        }

        $options = $options is null || $options === 0
            ? \FilesystemIterator::SKIP_DOTS
            : $options;

        // If the destination directory does not actually exist, we will go ahead and
        // create it recursively, which just gets the destination prepared to copy
        // the files over. Once we make the directory we'll proceed the copying.
        $this->ensureDirectoryExists($destination, 0777);

        $items = new \FilesystemIterator($directory, $options);

        foreach ($items as $entry) {
            // FilesystemIterator yields a like-typed ~SplFileInfo.
            /* HH_IGNORE[12011] Narrows the like type for typed calls. */
            $item = $entry as \SplFileInfo;
            // As we spin through items, we will check to see if the current file is actually
            // a directory or a file. When it is actually a directory we will need to call
            // back into this function recursively to keep copying these nested folders.
            $target = $destination.'/'.$item->getBasename();

            if ($item->isDir()) {
                $path = $item->getPathname();

                if (!$this->copyDirectory($path, $target, $options)) {
                    return false;
                }
            }
            // If the current items is just a regular file, we will just copy this to the new
            // location and keep looping. If for some reason the copy fails we'll bail out
            // and return false, so the developer is aware that the copy process failed.
            else if (!$this->copy($item->getPathname(), $target)) {
                return false;
            }
        }

        return true;
    }

    // Recursively delete a directory. The directory itself may be
    // optionally preserved.
    public function deleteDirectory(
        string $directory,
        bool $preserve = false,
    ): bool {
        if (!$this->isDirectory($directory)) {
            return false;
        }

        $items = new \FilesystemIterator($directory);

        foreach ($items as $entry) {
            // FilesystemIterator yields a like-typed ~SplFileInfo.
            /* HH_IGNORE[12011] Narrows the like type for typed calls. */
            $item = $entry as \SplFileInfo;
            // If the item is a directory, we can just recurse into the function and
            // delete that sub-directory otherwise we'll just delete the file and
            // keep iterating through each file until the directory is cleaned.
            if ($item->isDir() && !$item->isLink()) {
                $this->deleteDirectory($item->getPathname());
            }
            // If the item is just a file, we can go ahead and delete it since we're
            // just looping through and waxing all of the files in this directory
            // and calling directories recursively, so we delete the real path.
            else {
                $this->delete($item->getPathname());
            }
        }

        if (!$preserve) {
            \rmdir($directory);
        }

        return true;
    }

    // Remove all of the directories within a given directory.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function deleteDirectories(string $directory): bool {
        $allDirectories = $this->directories($directory);

        if (!C\is_empty($allDirectories)) {
            foreach ($allDirectories as $directoryName) {
                $this->deleteDirectory($directoryName);
            }

            return true;
        }

        return false;
    }

    // Empty the specified directory of all files and folders.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns whether it worked. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function cleanDirectory(string $directory): bool {
        return $this->deleteDirectory($directory, true);
    }
}
