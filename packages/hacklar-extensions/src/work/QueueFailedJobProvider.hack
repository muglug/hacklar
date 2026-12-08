namespace Hacklar;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\JobRetryRequested;
use type Illuminate\Queue\Failed\{
    CountableFailedJobProvider,
    FailedJobProviderInterface,
    PrunableFailedJobProvider,
};
use type Illuminate\Queue\WorkerEvent;

type FailedJobSummary =
    shape('id' => string, 'name' => string, 'attempts' => int);

final class QueueFailedJobProvider
    implements
        FailedJobProviderInterface,
        CountableFailedJobProvider,
        PrunableFailedJobProvider {
    public function __construct(
        private JobQueue $jobs,
        private string $connection,
        private string $queue,
        private ?Dispatcher<WorkerEvent> $events,
    ) {}

    public async function ids(?string $queue = null): Awaitable<vec<string>> {
        if ($queue is nonnull && $queue !== $this->queue) return vec[];
        return Vec\map(await $this->summaries(), $job ==> $job['id']);
    }

    public async function summaries(): Awaitable<vec<FailedJobSummary>> {
        return Vec\map(
            await $this->jobs->failed(),
            $row ==> shape(
                'id' => ($row['id'] ?? null) as string,
                'name' => ($row['name'] ?? null) as string,
                'attempts' => Value::integer($row['attempts'] ?? null),
            ),
        );
    }

    public async function all(): Awaitable<vec<FailedJob>> {
        return Vec\map(
            await $this->jobs->failedData(),
            $data ==> $this->job($data),
        );
    }

    public async function find(string $id): Awaitable<?FailedJob> {
        $data = C\first(await $this->jobs->failedData($id));
        return $data is null ? null : $this->job($data);
    }

    public async function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int> {
        if (
            ($connection is nonnull && $connection !== $this->connection) ||
            ($queue is nonnull && $queue !== $this->queue)
        ) return 0;
        return await $this->jobs->failedCount();
    }

    public async function forget(string $id): Awaitable<bool> {
        return await $this->jobs->forgetFailed($id, \time()) === 1;
    }

    public async function flush(
        ?int $hours = null,
        ?string $queue = null,
    ): Awaitable<int> {
        if ($queue is nonnull && $queue !== $this->queue) return 0;
        $age = $hours ?? 0;
        invariant($age >= 0 && $age <= 2147483647, 'Invalid failed-job age');
        return await $this->jobs->forgetFailed(null, \time() - $age * 3600);
    }

    public async function prune(\DateTimeInterface $before): Awaitable<int> {
        $deadline = (int)$before->getTimestamp();
        if ($deadline === \PHP_INT_MIN) return 0;
        return await $this->jobs
            ->forgetFailed(null, Math\minva(\time(), $deadline - 1));
    }

    public async function retry(string $id): Awaitable<bool> {
        $events = $this->events;
        if ($events is nonnull) {
            $job = await $this->find($id);
            if ($job is nonnull) {
                await $events->dispatchSafely(
                    new JobRetryRequested($job),
                    $failure ==> {
                        \error_log($failure->getMessage());
                    },
                );
            }
        }
        return await $this->jobs->retry($id);
    }

    private function job(FailedJobData $data): FailedJob {
        return new FailedJob(
            $data['id'],
            $this->connection,
            $this->queue,
            $data['name'],
            $data['attempts'],
            $data['payload'],
            $data['failed_at'],
        );
    }
}
