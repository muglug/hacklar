namespace Illuminate\Queue\Failed;

use type Hacklar\FailedJob;

// Laravel's failed-job store. log() is left off the interface: the queue's
// own provider records failures as part of the job's row, so only the
// standalone database and file providers have it.
interface FailedJobProviderInterface {
    public function ids(?string $queue = null): Awaitable<vec<string>>;
    public function all(): Awaitable<vec<FailedJob>>;
    public function find(string $id): Awaitable<?FailedJob>;
    public function forget(string $id): Awaitable<bool>;
    public function flush(
        ?int $hours = null,
        ?string $queue = null,
    ): Awaitable<int>;
}
