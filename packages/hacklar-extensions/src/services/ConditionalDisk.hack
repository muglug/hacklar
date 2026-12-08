namespace Hacklar;

use namespace HH\Lib\IO;

interface ConditionalDisk extends \Illuminate\Contracts\Filesystem\Filesystem {
    public function writeMissingStream(
        string $key,
        IO\ReadHandle $source,
    ): Awaitable<void>;
    public function writeMissing(
        string $key,
        string $contents,
    ): Awaitable<void>;
}
