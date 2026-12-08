namespace Illuminate\Contracts\Filesystem;

use namespace HH\Lib\IO;

/**
 * Laravel's \Illuminate\Contracts\Filesystem\Filesystem, as the storage
 * primitives each disk implements. They are async, and read() and write()
 * are Laravel's get() and put(); FilesystemAdapter builds exists, size,
 * lastModified, prepend, append, copy, move, allFiles and allDirectories
 * on them. Visibility is not part of the contract: disks here are private
 * or public as configured, not per file.
 */
interface Filesystem {
    // The "public" visibility setting.
    const string VISIBILITY_PUBLIC = 'public';

    // The "private" visibility setting.
    const string VISIBILITY_PRIVATE = 'private';

    public function stat(string $key): Awaitable<?\Hacklar\FileMetadata>;
    public function files(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>>;

    public function directories(
        string $directory,
        bool $recursive,
    ): Awaitable<vec<string>>;
    public function makeDirectory(string $key): Awaitable<void>;
    public function directoryExists(string $key): Awaitable<bool>;
    public function deleteDirectory(string $key): Awaitable<void>;
    public function readStream(string $key): Awaitable<?IO\CloseableReadHandle>;
    public function writeStream(
        string $key,
        IO\ReadHandle $source,
        ?int $limit = null,
    ): Awaitable<void>;
    public function read(string $key): Awaitable<?string>;
    public function write(string $key, string $contents): Awaitable<void>;
    public function delete(string $key): Awaitable<void>;
}
