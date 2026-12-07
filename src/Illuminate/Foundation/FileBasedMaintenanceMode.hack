namespace Illuminate\Foundation;

use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};
use type Illuminate\Filesystem\LocalFilesystemAdapter;

final class FileBasedMaintenanceMode implements MaintenanceMode {
    const string MARKER = 'down';

    private LocalFilesystemAdapter $disk;

    public function __construct(private string $directory) {
        $this->disk = new LocalFilesystemAdapter($directory);
    }

    public function activate(MaintenanceModePayload $payload): void {
        $this->disk->put(self::MARKER, \json_encode($payload) as string);
    }

    public function deactivate(): Awaitable<void> {
        return $this->disk->delete(self::MARKER);
    }

    public function active(): bool {
        $path = $this->path();
        \clearstatcache();
        return \is_file($path) && !\is_link($path);
    }

    public function data(): ?MaintenanceModePayload {
        \clearstatcache();
        try {
            $json = $this->disk->get(self::MARKER);
        } catch (\TypeAssertionException $error) {
            // Another process can remove the marker after the existence check.
            if (!$this->active()) return null;
            throw $error;
        }
        if ($json is null) return null;
        $payload = \json_decode($json, true, 16, \JSON_FB_HACK_ARRAYS);
        if ($payload === vec[]) return shape();
        invariant(
            $payload is MaintenanceModePayload,
            'Invalid maintenance mode payload',
        );
        return $payload;
    }

    private function path(): string {
        return $this->directory.'/'.self::MARKER;
    }
}
