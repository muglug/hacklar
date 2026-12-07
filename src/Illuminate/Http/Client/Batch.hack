namespace Illuminate\Http\Client;

use namespace HH\Lib\C;
use type Illuminate\Support\Defer\DeferredCallbackCollection;

type BatchBefore = (function(Batch): void);
type BatchProgress = (function(Batch, arraykey, Response): void);
type BatchFailure = (function(Batch, arraykey, PoolResult): void);
type BatchSettled = (function(Batch, PoolResults): void);

final class Batch extends Pool {
    private \DateTimeImmutable $createdAt;
    private ?\DateTimeImmutable $finishedAt = null;
    private int $pendingRequests = 0;
    private int $failedRequests = 0;
    private bool $inProgress = false;
    private int $concurrencyLimit = 0;
    private ?BatchBefore $beforeCallback = null;
    private ?BatchProgress $progressCallback = null;
    private ?BatchFailure $catchCallback = null;
    private ?BatchSettled $thenCallback = null;
    private ?BatchSettled $finallyCallback = null;

    public function __construct(?Factory $factory = null) {
        parent::__construct($factory);
        $this->createdAt = new \DateTimeImmutable();
    }

    public function before(BatchBefore $callback): this {
        $this->beforeCallback = $callback;
        return $this;
    }

    public function progress(BatchProgress $callback): this {
        $this->progressCallback = $callback;
        return $this;
    }

    public function catch(BatchFailure $callback): this {
        $this->catchCallback = $callback;
        return $this;
    }

    public function then(BatchSettled $callback): this {
        $this->thenCallback = $callback;
        return $this;
    }

    public function finally(BatchSettled $callback): this {
        $this->finallyCallback = $callback;
        return $this;
    }

    public function concurrency(int $limit): this {
        invariant($limit > 0, 'Batch concurrency must be positive');
        $this->concurrencyLimit = $limit;
        return $this;
    }

    public function defer(DeferredCallbackCollection $callbacks): void {
        $callbacks->push(async () ==> {
            await $this->send();
        });
    }

    public async function send(): Awaitable<PoolResults> {
        $this->assertCanRegister();
        $this->pendingRequests = 0;
        foreach ($this->getRequests() as $_)
            $this->incrementPendingRequests();
        $this->failedRequests = 0;
        $this->finishedAt = null;
        $this->inProgress = true;
        try {
            $before = $this->beforeCallback;
            if ($before is nonnull) $before($this);
            $results = await $this->execute(
                $this->concurrencyLimit,
                ($key, $result) ==> $this->settled($key, $result),
            );
            $then = $this->thenCallback;
            if (!$this->hasFailures() && $then is nonnull)
                $then($this, $results);
            $finally = $this->finallyCallback;
            if ($finally is nonnull) $finally($this, $results);
            $this->finishedAt = new \DateTimeImmutable();
            return $results;
        } finally {
            $this->inProgress = false;
        }
    }

    protected function assertCanRegister(): void {
        if ($this->inProgress) throw new BatchInProgressException();
    }

    protected function incrementPendingRequests(): void {
        $this->pendingRequests++;
    }

    protected function decrementPendingRequests(): void {
        $this->pendingRequests--;
    }

    protected function incrementFailedRequests(): void {
        $this->failedRequests++;
    }

    private function settled(arraykey $key, PoolResult $result): void {
        $this->decrementPendingRequests();
        if ($result is Response && $result->successful()) {
            $progress = $this->progressCallback;
            if ($progress is nonnull) $progress($this, $key, $result);
        } else if ($result is \Throwable || $result->failed()) {
            $this->incrementFailedRequests();
            $catch = $this->catchCallback;
            if ($catch is nonnull) $catch($this, $key, $result);
        }
    }

    public function totalRequests(): int {
        return C\count($this->getRequests());
    }

    public function pendingRequests(): int {
        return $this->finished() || $this->inProgress
            ? $this->pendingRequests
            : $this->totalRequests();
    }

    public function failedRequests(): int {
        return $this->failedRequests;
    }

    public function processedRequests(): int {
        return $this->totalRequests() - $this->pendingRequests();
    }

    public function hasFailures(): bool {
        return $this->failedRequests() > 0;
    }

    public function finished(): bool {
        return $this->finishedAt() is nonnull;
    }

    public function createdAt(): \DateTimeImmutable {
        return $this->createdAt;
    }

    public function finishedAt(): ?\DateTimeImmutable {
        return $this->finishedAt;
    }
}
