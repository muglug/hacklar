namespace Illuminate\Foundation;

use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};

final class ArrayMaintenanceMode implements MaintenanceMode {
    private ?MaintenanceModePayload $payload = null;

    public function activate(MaintenanceModePayload $payload): void {
        $this->payload = $payload;
    }

    public async function deactivate(): Awaitable<void> {
        $this->payload = null;
    }

    public function active(): bool {
        return $this->payload is nonnull;
    }

    public function data(): ?MaintenanceModePayload {
        return $this->payload;
    }
}
