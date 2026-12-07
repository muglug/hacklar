namespace Illuminate\Contracts\Foundation;

type MaintenanceModePayload = shape(
    ?'redirect' => ?string,
    ?'retry' => ?arraykey,
    ?'refresh' => ?arraykey,
    ?'secret' => ?string,
    ?'status' => ?int,
    ?'template' => ?string,
);

interface MaintenanceMode {
    public function activate(MaintenanceModePayload $payload): void;
    public function deactivate(): Awaitable<void>;
    public function active(): bool;
    public function data(): ?MaintenanceModePayload;
}
