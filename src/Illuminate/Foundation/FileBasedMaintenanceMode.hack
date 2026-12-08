namespace Illuminate\Foundation;

use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};
use type Illuminate\Filesystem\LocalFilesystemAdapter;
use type Hacklar\MaintenancePayload;

final class FileBasedMaintenanceMode implements MaintenanceMode {
    const string MARKER = 'down';

    private LocalFilesystemAdapter $disk;

    public function __construct(private string $directory) {
        $this->disk = new LocalFilesystemAdapter($directory);
    }

    public async function activate(
        MaintenanceModePayload $payload,
    ): Awaitable<void> {
        $this->disk->writeNow(self::MARKER, \json_encode($payload) as string);
    }

    public async function deactivate(): Awaitable<void> {
        await $this->disk->delete(self::MARKER);
    }

    public async function active(): Awaitable<bool> {
        $path = $this->path();
        \clearstatcache();
        return \is_file($path) && !\is_link($path);
    }

    public async function data(): Awaitable<?MaintenanceModePayload> {
        \clearstatcache();
        try {
            $json = $this->disk->readNow(self::MARKER);
        } catch (\TypeAssertionException $error) {
            // Another process can remove the marker after the existence check.
            if (!await $this->active()) return null;
            throw $error;
        }
        if ($json is null) return null;
        return MaintenancePayload::decode(
            \json_decode($json, true, 16, \JSON_FB_HACK_ARRAYS),
        );
    }

    protected function path(): string {
        return $this->directory.'/'.self::MARKER;
    }
}
