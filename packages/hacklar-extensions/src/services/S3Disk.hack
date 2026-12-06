namespace Hacklar;

use namespace HH\Lib\{File, IO, OS, Regex, Str, Vec};
type FileMetadata = shape('size' => int, 'modified' => int, 'type' => string);
interface StorageDisk {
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
interface ConditionalDisk extends \Hacklar\StorageDisk {
    public function writeMissingStream(
        string $key,
        IO\ReadHandle $source,
    ): Awaitable<void>;
    public function writeMissing(
        string $key,
        string $contents,
    ): Awaitable<void>;
}
