namespace Illuminate\Queue\Failed;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{Clock, FailedJob};
use type Illuminate\Contracts\Cache\LockProvider;

type FileFailedJobRecord = shape(
    'id' => string,
    'connection' => string,
    'queue' => string,
    'payload' => string,
    'exception' => string,
    'failed_at' => string,
    'failed_at_timestamp' => int,
);

/**
 * Laravel's FileFailedJobProvider: the newest $limit failures as a JSON
 * array in one file, newest first, each keyed by its payload's uuid. Writes
 * hold the "laravel-failed-jobs" lock when a lock provider is given, as
 * Laravel's do.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class FileFailedJobProvider
    implements
        CountableFailedJobProvider,
        FailedJobProviderInterface,
        PrunableFailedJobProvider {
    public function __construct(
        protected string $path,
        protected int $limit = 100,
        protected ?(function(): LockProvider) $lockProviderResolver = null,
        protected ?Clock $clock = null,
    ) {}

    // Records a failure and returns the payload's uuid.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: log returns the failure id. */
    public function log(
        string $connection,
        string $queue,
        string $payload,
        \Throwable $exception,
    ): Awaitable<string> {
        return $this->lock(async () ==> {
            $id = FailedJob::payloadValue($payload, 'uuid');
            invariant($id is string, 'The failed job payload has no uuid');
            $failedAt = $this->now();
            $jobs = Vec\concat(
                vec[shape(
                    'id' => $id,
                    'connection' => $connection,
                    'queue' => $queue,
                    'payload' => $payload,
                    'exception' => FailedJob::describe($exception),
                    'failed_at' => $failedAt->format('Y-m-d H:i:s') as string,
                    'failed_at_timestamp' => $failedAt->getTimestamp(),
                )],
                $this->read(),
            );
            $this->write(Vec\take($jobs, $this->limit));
            return $id;
        });
    }

    public async function ids(?string $queue = null): Awaitable<vec<string>> {
        return Vec\map(
            Vec\filter(
                $this->read(),
                $job ==> $queue is null || $job['queue'] === $queue,
            ),
            $job ==> $job['id'],
        );
    }

    public async function all(): Awaitable<vec<FailedJob>> {
        return Vec\map($this->read(), $job ==> self::job($job));
    }

    public async function find(string $id): Awaitable<?FailedJob> {
        $job = C\find($this->read(), $job ==> $job['id'] === $id);
        return $job is null ? null : self::job($job);
    }

    public function forget(string $id): Awaitable<bool> {
        return $this->lock(async () ==> {
            $jobs = $this->read();
            $pruned = Vec\filter($jobs, $job ==> $job['id'] !== $id);
            $this->write($pruned);
            return C\count($jobs) !== C\count($pruned);
        });
    }

    public function flush(
        ?int $hours = null,
        ?string $queue = null,
    ): Awaitable<int> {
        $before = $this->now()->getTimestamp() - ($hours ?? 0) * 3600;
        return $this->lock(async () ==> {
            $jobs = $this->read();
            $kept = Vec\filter(
                $jobs,
                $job ==> !(
                    $job['failed_at_timestamp'] <= $before &&
                    ($queue is null || $job['queue'] === $queue)
                ),
            );
            $this->write($kept);
            return C\count($jobs) - C\count($kept);
        });
    }

    public function prune(\DateTimeInterface $before): Awaitable<int> {
        return $this->lock(async () ==> {
            $jobs = $this->read();
            $kept = Vec\filter(
                $jobs,
                $job ==> $job['failed_at_timestamp'] > $before->getTimestamp(),
            );
            $this->write($kept);
            return C\count($jobs) - C\count($kept);
        });
    }

    public async function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int> {
        return C\count(Vec\filter(
            $this->read(),
            $job ==> (
                $connection is null || $job['connection'] === $connection
            ) &&
                ($queue is null || $job['queue'] === $queue),
        ));
    }

    protected async function lock<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $resolver = $this->lockProviderResolver;
        if ($resolver is null) return await $callback();
        return await $resolver()
            ->lock('laravel-failed-jobs', 5)
            ->block(10, $callback);
    }

    protected function read(): vec<FileFailedJobRecord> {
        if (!\file_exists($this->path)) return vec[];
        $content = \file_get_contents($this->path);
        if (!$content is string || Str\trim($content) === '') return vec[];
        $decoded = FailedJob::decode($content);
        if (!$decoded is vec<_>) return vec[];
        $jobs = vec[];
        foreach ($decoded as $job) {
            if (!$job is dict<_, _>) continue;
            $jobs[] = shape(
                'id' => (string)($job['id'] ?? ''),
                'connection' => (string)($job['connection'] ?? ''),
                'queue' => (string)($job['queue'] ?? ''),
                'payload' => (string)($job['payload'] ?? ''),
                'exception' => (string)($job['exception'] ?? ''),
                'failed_at' => (string)($job['failed_at'] ?? ''),
                'failed_at_timestamp' =>
                    \Hacklar\Value::integer($job['failed_at_timestamp'] ?? 0),
            );
        }
        return $jobs;
    }

    protected function write(vec<FileFailedJobRecord> $jobs): void {
        \file_put_contents(
            $this->path,
            \json_encode($jobs, \JSON_PRETTY_PRINT),
        );
    }

    private static function job(FileFailedJobRecord $job): FailedJob {
        return FailedJob::logged(
            $job['id'],
            $job['connection'],
            $job['queue'],
            $job['payload'],
            $job['exception'],
            $job['failed_at_timestamp'],
        );
    }

    private function now(): \DateTimeImmutable {
        return $this->clock?->now() ?? new \DateTimeImmutable();
    }
}
