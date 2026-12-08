namespace Hacklar;

use namespace HH\Lib\{IO, Str};

// A disk that encrypts what it writes to another disk; Laravel's disk
// methods come from FilesystemAdapter.
final class EncryptedDisk extends \Illuminate\Filesystem\FilesystemAdapter {
    public function __construct(
        private \Illuminate\Contracts\Filesystem\Filesystem $disk,
        private \Illuminate\Encryption\Encrypter $crypt,
        dict<string, mixed> $config = dict[],
    ) {
        parent::__construct($config);
    }
    public async function read(string $key): Awaitable<?string> {
        $value = await $this->disk->read($key);
        return $value is null ? null : $this->crypt->decryptString($value);
    }
    public async function stat(string $key): Awaitable<?\Hacklar\FileMetadata> {
        $meta = await $this->disk->stat($key);
        if ($meta is null) return null;
        $plain = await $this->read($key);
        if ($plain is null) return null;
        $meta['size'] = Str\length($plain);
        $info = \finfo_open(\FILEINFO_MIME_TYPE) as resource;
        try {
            $meta['type'] = \finfo_buffer($info, $plain);
        } finally {
            \finfo_close($info);
        }
        return $meta;
    }
    public function files(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        return $this->disk->files($directory, $recursive);
    }
    public function directories(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        return $this->disk->directories($directory, $recursive);
    }
    public function makeDirectory(string $key): Awaitable<bool> {
        return $this->disk->makeDirectory($key);
    }
    public function directoryExists(string $key): Awaitable<bool> {
        return $this->disk->directoryExists($key);
    }
    public function deleteDirectory(string $key): Awaitable<bool> {
        return $this->disk->deleteDirectory($key);
    }
    public async function readStream(
        string $key,
    ): Awaitable<?IO\CloseableReadHandle> {
        // The existing envelope authenticates the complete object before any bytes are exposed.
        $plaintext = await $this->read($key);
        return $plaintext is null ? null : new IO\MemoryHandle($plaintext);
    }
    public async function writeStream(
        string $key,
        IO\ReadHandle $source,
        ?int $limit = null,
    ): Awaitable<bool> {
        $buffer = new IO\MemoryHandle();
        await \Hacklar\FileTransfer::pipe($source, $buffer, $limit);
        await $this->write($key, $buffer->getBuffer());
        return true;
    }
    public function write(string $key, string $contents): Awaitable<void> {
        return $this->disk->write($key, $this->crypt->encryptString($contents));
    }
    public function delete(string $key): Awaitable<bool> {
        return $this->disk->delete($key);
    }
}
