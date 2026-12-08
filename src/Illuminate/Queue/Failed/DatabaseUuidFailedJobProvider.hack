namespace Illuminate\Queue\Failed;

use namespace HH\Lib\Vec;
use type Hacklar\{Clock, Comparison, Executor, FailedJob, Sql};
use type Illuminate\Database\ConnectionResolverInterface;

/**
 * Laravel's DatabaseUuidFailedJobProvider: failed jobs as rows of a
 * failed_jobs table keyed by the payload's uuid, with an auto-increment id
 * that orders them, as Laravel's failed_jobs migration creates it. A
 * record's id is its uuid. failed_at is a UTC "Y-m-d H:i:s" string, as
 * Laravel writes it. prune deletes in one statement where Laravel deletes
 * 1000 rows at a time, since SQLite has no DELETE ... LIMIT.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DatabaseUuidFailedJobProvider
    implements
        CountableFailedJobProvider,
        FailedJobProviderInterface,
        PrunableFailedJobProvider {
    public function __construct(
        protected ConnectionResolverInterface $resolver,
        protected ?string $database,
        protected string $table,
        protected ?Clock $clock = null,
    ) {}

    // Records a failure and returns the payload's uuid.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: log returns the failure id. */
    public async function log(
        string $connection,
        string $queue,
        string $payload,
        \Throwable $exception,
    ): Awaitable<string> {
        $uuid = FailedJob::payloadValue($payload, 'uuid');
        invariant($uuid is string, 'The failed job payload has no uuid');
        await $this->getTable()->execute(
            Sql::raw('INSERT INTO ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(
                    ' (uuid, connection, queue, payload, exception, failed_at) VALUES (',
                ))
                ->then(Sql::join(
                    Vec\map(
                        vec[
                            $uuid,
                            $connection,
                            $queue,
                            $payload,
                            FailedJob::describe($exception),
                            FailedJob::formatFailedAt($this->now()),
                        ],
                        $value ==> Sql::value($value),
                    ),
                    Sql::raw(', '),
                ))
                ->then(Sql::raw(')')),
        );
        return $uuid;
    }

    public async function ids(?string $queue = null): Awaitable<vec<string>> {
        $rows = (
            await $this->getTable()->execute(
                Sql::raw('SELECT uuid FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(self::where(
                        $queue is null
                            ? vec[]
                            : vec[
                                Sql::compare('queue', Comparison::EQ, $queue),
                            ],
                    ))
                    ->then(Sql::raw(' ORDER BY id DESC')),
            )
        )['rows'];
        return Vec\map(
            $rows,
            $row ==> (string)\Hacklar\Value::scalar($row['uuid'] ?? null),
        );
    }

    public async function all(): Awaitable<vec<FailedJob>> {
        $rows = (
            await $this->getTable()->execute(
                Sql::raw(
                    'SELECT uuid, connection, queue, payload, exception, failed_at FROM ',
                )
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' ORDER BY id DESC')),
            )
        )['rows'];
        return Vec\map($rows, $row ==> FailedJob::fromRecord($row, 'uuid'));
    }

    public async function find(string $id): Awaitable<?FailedJob> {
        $row = (
            await $this->getTable()->execute(
                Sql::raw(
                    'SELECT uuid, connection, queue, payload, exception, failed_at FROM ',
                )
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::compare('uuid', Comparison::EQ, $id)),
            )
        )['rows'][0] ??
            null;
        return $row is null ? null : FailedJob::fromRecord($row, 'uuid');
    }

    public async function forget(string $id): Awaitable<bool> {
        return await $this->delete(
            vec[Sql::compare('uuid', Comparison::EQ, $id)],
        ) >
            0;
    }

    public function flush(
        ?int $hours = null,
        ?string $queue = null,
    ): Awaitable<int> {
        $where = vec[];
        if ($hours is nonnull && $hours !== 0)
            $where[] = Sql::compare(
                'failed_at',
                Comparison::LTE,
                FailedJob::formatFailedAt(
                    $this->now()->modify('-'.(string)$hours.' hours'),
                ),
            );
        if ($queue is nonnull)
            $where[] = Sql::compare('queue', Comparison::EQ, $queue);
        return $this->delete($where);
    }

    public function prune(\DateTimeInterface $before): Awaitable<int> {
        return $this->delete(vec[Sql::compare(
            'failed_at',
            Comparison::LT,
            FailedJob::formatFailedAt($before),
        )]);
    }

    public async function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int> {
        $where = vec[];
        if ($connection is nonnull && $connection !== '')
            $where[] = Sql::compare('connection', Comparison::EQ, $connection);
        if ($queue is nonnull && $queue !== '')
            $where[] = Sql::compare('queue', Comparison::EQ, $queue);
        $row = (
            await $this->getTable()->execute(
                Sql::raw('SELECT COUNT(*) AS total FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(self::where($where)),
            )
        )['rows'][0] ??
            dict[];
        return \Hacklar\Value::integer($row['total'] ?? 0);
    }

    public function getTable(): Executor {
        return $this->resolver->connection($this->database);
    }

    private async function delete(vec<Sql> $where): Awaitable<int> {
        return (
            await $this->getTable()->execute(
                Sql::raw('DELETE FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(self::where($where)),
            )
        )['affected'];
    }

    private static function where(vec<Sql> $clauses): Sql {
        return $clauses === vec[]
            ? Sql::raw('')
            : Sql::raw(' WHERE ')->then(Sql::allOf($clauses));
    }

    private function now(): \DateTimeImmutable {
        return $this->clock?->now() ?? new \DateTimeImmutable();
    }
}
