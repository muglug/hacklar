namespace Illuminate\Foundation;

use type Illuminate\Contracts\Cache\Repository;
use type Illuminate\Contracts\Foundation\{
    MaintenanceMode,
    MaintenanceModePayload,
};
use type Hacklar\MaintenancePayload;

final class CacheBasedMaintenanceMode implements MaintenanceMode {
    const string KEY = 'illuminate:foundation:down';

    public function __construct(
        private Repository $store,
        private string $key = self::KEY,
    ) {}

    public async function activate(
        MaintenanceModePayload $payload,
    ): Awaitable<void> {
        invariant(
            await $this->getStore()->put($this->key, $payload),
            'Could not write maintenance mode to the cache',
        );
    }

    public async function deactivate(): Awaitable<void> {
        await $this->getStore()->forget($this->key);
    }

    public async function active(): Awaitable<bool> {
        return (await $this->getStore()->get($this->key)) is nonnull;
    }

    protected function getStore(): Repository {
        return $this->store;
    }

    public async function data(): Awaitable<?MaintenanceModePayload> {
        $payload = await $this->getStore()->get($this->key);
        return $payload is null ? null : MaintenancePayload::decode($payload);
    }
}
