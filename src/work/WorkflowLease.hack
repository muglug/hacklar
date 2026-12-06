namespace Lara;

use namespace HH\Lib\Math;

final class WorkflowLeaseLost extends \RuntimeException {}

final class WorkflowLease {
  const int DEFAULT_SECONDS = 60;

  private TaskContext $timer;
  private Awaitable<void> $renewal;
  private bool $lost = false;

  private function __construct(private CacheLock $lock, private int $ttl) {
    $this->timer = new TaskContext();
    $this->renewal = $this->renew();
  }

  public static async function acquire(
    Database $db,
    string $id,
    int $ttl,
  ): Awaitable<?WorkflowLease> {
    invariant(
      $ttl > 0 && $ttl <= Math\int_div(\PHP_INT_MAX, 1000000),
      'Invalid workflow lease duration',
    );
    $lock = await CacheLock::acquire($db, 'workflow:'.$id, $ttl);
    return $lock is null ? null : new WorkflowLease($lock, $ttl);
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
    } catch (TaskCancelled $_) {
    } catch (\Throwable $_) {
      $this->lost = true;
    }
  }

  public async function owns(Executor $db): Awaitable<bool> {
    if ($this->lost) return false;
    if (!await $this->lock->ownsSql($db)) $this->lost = true;
    return !$this->lost;
  }

  public async function check(Executor $db): Awaitable<void> {
    if (!await $this->owns($db))
      throw new WorkflowLeaseLost('Workflow lease lost');
  }

  public async function release(): Awaitable<void> {
    $this->lost = true;
    $this->timer->cancel();
    await $this->renewal;
    await $this->lock->release();
  }
}
