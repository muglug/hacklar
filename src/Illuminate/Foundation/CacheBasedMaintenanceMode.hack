namespace Illuminate\Foundation;

use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};
use type Hacklar\MaintenancePayload;

final class CacheBasedMaintenanceMode implements MaintenanceMode {
    const string KEY = 'illuminate:foundation:down';

    public function __construct(
        private Store $store,
        private string $key = self::KEY,
    ) {}

    public async function activate(
        MaintenanceModePayload $payload,
    ): Awaitable<void> {
        invariant(
            await $this->store->put($this->key, $payload),
            'Could not write maintenance mode to the cache',
        );
    }

    public async function deactivate(): Awaitable<void> {
        await $this->store->forget($this->key);
    }

    public async function active(): Awaitable<bool> {
        return (await $this->store->get($this->key)) is nonnull;
    }

    public async function data(): Awaitable<?MaintenanceModePayload> {
        $payload = await $this->store->get($this->key);
        return $payload is null ? null : MaintenancePayload::decode($payload);
    }
}
