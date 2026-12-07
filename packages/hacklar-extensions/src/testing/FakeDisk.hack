namespace Hacklar\Testing;

use namespace HH\Lib\OS;
use namespace Hacklar;
final class FakeDisk implements \IAsyncDisposable {
    public \Illuminate\Filesystem\LocalFilesystemAdapter $disk;

    private function __construct(private string $root) {
        invariant(\mkdir($root.'/files', 0700), 'Cannot create fake disk');
        $this->disk =
            new \Illuminate\Filesystem\LocalFilesystemAdapter($root.'/files');
    }

    <<__ReturnDisposable>>
    public static function create(): \Hacklar\Testing\FakeDisk {
        return new self(OS\mkdtemp(\sys_get_temp_dir().'/lara-storage-XXXXXX'));
    }

    public async function assertContents(
        string $key,
        string $expected,
    ): Awaitable<void> {
        invariant(
            await $this->disk->read($key) === $expected,
            'Unexpected contents for %s',
            $key,
        );
    }

    public async function assertMissing(string $key): Awaitable<void> {
        invariant(
            await $this->disk->stat($key) is null,
            'Expected %s to be absent',
            $key,
        );
    }

    public async function __disposeAsync(): Awaitable<void> {
        await (
            new \Illuminate\Filesystem\LocalFilesystemAdapter($this->root)
        )->deleteDirectory('files');
        invariant(\rmdir($this->root), 'Cannot remove temporary disk');
    }
}
