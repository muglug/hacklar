namespace Illuminate\Queue\Failed;

use type Hacklar\FailedJob;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Exposes the Laravel failed-job read and retention contract. */
interface FailedJobProviderInterface {
    public function ids(?string $queue = null): Awaitable<vec<string>>;
    public function all(): Awaitable<vec<FailedJob>>;
    public function find(string $id): Awaitable<?FailedJob>;
    public function forget(string $id): Awaitable<bool>;
    public function flush(?int $hours = null): Awaitable<int>;
}
