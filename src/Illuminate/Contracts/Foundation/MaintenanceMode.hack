namespace Illuminate\Contracts\Foundation;

type MaintenanceModePayloadFor<TPath> = shape(
    ?'except' => ?vec<TPath>,
    ?'redirect' => ?string,
    ?'retry' => ?arraykey,
    ?'refresh' => ?arraykey,
    ?'secret' => ?string,
    ?'status' => ?int,
    ?'template' => ?string,
);
type MaintenanceModePayload = MaintenanceModePayloadFor<string>;

interface MaintenanceMode {
    public function activate(MaintenanceModePayload $payload): Awaitable<void>;
    public function deactivate(): Awaitable<void>;
    public function active(): Awaitable<bool>;
    public function data(): Awaitable<?MaintenanceModePayload>;
}
