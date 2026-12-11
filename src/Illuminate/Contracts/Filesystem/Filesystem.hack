namespace Illuminate\Contracts\Filesystem;

use namespace HH\Lib\IO;
use type HackCompat\Filesystem\{FileSource, StorageOptions};

/**
 * Laravel's \Illuminate\Contracts\Filesystem\Filesystem. It carries
 * Laravel's methods (get, put, exists, size, copy, move and the rest,
 * async) and, as there is no Flysystem, the storage primitives each disk
 * implements (stat, read, write, files, the streams and directories), which
 * Flysystem's adapter interface supplies in Laravel. FilesystemAdapter
 * builds Laravel's methods on the primitives, so a disk extends it and
 * implements only those. Visibility is per disk, not per file:
 * getVisibility() reports the configured one.
 */
interface Filesystem {
    // The "public" visibility setting.
    const string VISIBILITY_PUBLIC = 'public';

    // The "private" visibility setting.
    const string VISIBILITY_PRIVATE = 'private';

    public function stat(string $key): Awaitable<?\Hacklar\FileMetadata>;
    public function files(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>>;

    public function directories(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>>;
    public function makeDirectory(string $path): Awaitable<bool>;
    public function directoryExists(string $path): Awaitable<bool>;
    public function deleteDirectory(string $directory): Awaitable<bool>;
    public function readStream(
        string $path,
    ): Awaitable<?IO\CloseableReadHandle>;
    public function writeStream(
        string $path,
        IO\ReadHandle $resource,
        ?int $limit = null,
    ): Awaitable<bool>;
    public function read(string $location): Awaitable<?string>;
    public function write(string $location, string $contents): Awaitable<void>;
    public function delete(string $paths): Awaitable<bool>;

    // Get the full path to the file at the given path.
    public function path(string $path): string;

    // Determine if a file or directory exists.
    public function exists(string $path): Awaitable<bool>;

    // Get the contents of a file; null when it is missing.
    public function get(string $path): Awaitable<?string>;

    // Write the contents of a file.
    public function put(
        string $path,
        FileSource $contents,
        StorageOptions $options = dict[],
    ): Awaitable<bool>;

    // Store the uploaded file on the disk under a generated name.
    public function putFile(
        string $path,
        FileSource $file,
        StorageOptions $options = dict[],
    ): Awaitable<?string>;

    // Store the uploaded file on the disk with a given name.
    public function putFileAs(
        string $path,
        FileSource $file,
        string $name,
        StorageOptions $options = dict[],
    ): Awaitable<?string>;

    // Get the visibility for the given path.
    public function getVisibility(string $path): string;

    // Set the visibility for the given path.
    public function setVisibility(string $path, string $visibility): bool;

    // Prepend to a file.
    public function prepend(
        string $path,
        string $data,
        string $separator = "\n",
    ): Awaitable<bool>;

    // Append to a file.
    public function append(
        string $path,
        string $data,
        string $separator = "\n",
    ): Awaitable<bool>;

    // Copy a file to a new location.
    public function copy(string $from, string $to): Awaitable<bool>;

    // Move a file to a new location.
    public function move(string $from, string $to): Awaitable<bool>;

    // Get the file size of a given file.
    public function size(string $path): Awaitable<int>;

    // Get the file's last modification time.
    public function lastModified(string $path): Awaitable<int>;

    // Get all of the files from the given directory (recursive).
    public function allFiles(?string $directory = null): Awaitable<vec<string>>;

    // Get all (recursive) of the directories within a given directory.
    public function allDirectories(
        ?string $directory = null,
    ): Awaitable<vec<string>>;
}
