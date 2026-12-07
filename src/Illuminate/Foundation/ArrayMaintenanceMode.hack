namespace Illuminate\Foundation;

use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};

final class ArrayMaintenanceMode implements MaintenanceMode {
    private ?MaintenanceModePayload $payload = null;

    public async function activate(
        MaintenanceModePayload $payload,
    ): Awaitable<void> {
        $this->payload = $payload;
    }

    public async function deactivate(): Awaitable<void> {
        $this->payload = null;
    }

    public async function active(): Awaitable<bool> {
        return $this->payload is nonnull;
    }

    public async function data(): Awaitable<?MaintenanceModePayload> {
        return $this->payload;
    }
}
