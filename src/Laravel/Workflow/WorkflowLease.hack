namespace Laravel\Workflow;

use namespace HH\Lib\Math;
final class WorkflowLease {
    const int DEFAULT_SECONDS = 60;

    private \Laravel\Task\TaskContext $timer;
    private Awaitable<void> $renewal;
    private bool $lost = false;

    private function __construct(
        private \Illuminate\Cache\DatabaseLock $lock,
        private int $ttl,
    ) {
        $this->timer = new \Laravel\Task\TaskContext();
        $this->renewal = $this->renew();
    }

    public static async function acquire(
        \Illuminate\Database\Connection $db,
        string $id,
        int $ttl,
    ): Awaitable<?\Laravel\Workflow\WorkflowLease> {
        invariant(
            $ttl > 0 && $ttl <= Math\int_div(\PHP_INT_MAX, 1000000),
            'Invalid workflow lease duration',
        );
        $lock = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'workflow:'.$id,
            $ttl,
        );
        if (!await $lock->acquire()) $lock = null;
        return $lock is null
            ? null
            : new \Laravel\Workflow\WorkflowLease($lock, $ttl);
    }

    private async function renew(): Awaitable<void> {
        // The lock uses whole seconds. Renew several times within each term.
        $interval = Math\int_div($this->ttl * 1000, 4);
        try {
            while (!$this->lost) {
                await $this->timer->pause($interval);
                $renewed = await $this->lock->refresh($this->ttl);
                if (!$renewed) $this->lost = true;
            }
        } catch (\Laravel\Task\TaskCancelled $_) {
        } catch (\Throwable $_) {
            $this->lost = true;
        }
    }

    public async function owns(\Hacklar\Executor $db): Awaitable<bool> {
        if ($this->lost) return false;
        if (!await $this->lock->ownsSql($db)) $this->lost = true;
        return !$this->lost;
    }

    public async function check(\Hacklar\Executor $db): Awaitable<void> {
        if (!await $this->owns($db))
            throw
                new \Laravel\Workflow\WorkflowLeaseLost('Workflow lease lost');
    }

    public async function release(): Awaitable<void> {
        $this->lost = true;
        $this->timer->cancel();
        await $this->renewal;
        await $this->lock->release();
    }
}
