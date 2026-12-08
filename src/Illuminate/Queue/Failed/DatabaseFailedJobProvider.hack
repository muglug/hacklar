namespace Illuminate\Queue\Failed;

use namespace HH\Lib\Vec;
use type Hacklar\{Clock, Comparison, Executor, FailedJob, Sql};
use type Illuminate\Database\ConnectionResolverInterface;

/**
 * Laravel's DatabaseFailedJobProvider: failed jobs as rows of a
 * failed_jobs table with an auto-increment id, connection, queue, payload,
 * exception and failed_at. failed_at is a UTC "Y-m-d H:i:s" string, as
 * Laravel writes it. Ids are returned as strings, the type every
 * FailedJobProviderInterface implementation shares; Laravel returns
 * integers. prune deletes in one statement where Laravel deletes 1000 rows
 * at a time, since SQLite has no DELETE ... LIMIT.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DatabaseFailedJobProvider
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

    // Records a failure and returns its id.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: log returns the failure id. */
    public async function log(
        string $connection,
        string $queue,
        string $payload,
        \Throwable $exception,
    ): Awaitable<string> {
        $db = $this->getTable();
        $insert = Sql::raw('INSERT INTO ')
            ->then(Sql::identifier($this->table))
            ->then(Sql::raw(
                ' (connection, queue, payload, exception, failed_at) VALUES (',
            ))
            ->then(Sql::join(
                Vec\map(
                    vec[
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
            ->then(Sql::raw(')'));
        $lastId = $db->dialect() === \Hacklar\Dialect::SQLITE
            ? Sql::raw('SELECT last_insert_rowid() AS id')
            : Sql::raw('SELECT LAST_INSERT_ID() AS id');
        $insertGetId = async (Executor $executor) ==> {
            await $executor->execute($insert);
            $row = (await $executor->execute($lastId))['rows'][0] ?? dict[];
            return (string)\Hacklar\Value::integer($row['id'] ?? null);
        };
        // The id is read on the connection that ran the insert.
        if ($db is \Illuminate\Database\Connection) {
            return await $db->transaction($tx ==> $insertGetId($tx));
        }
        return await $insertGetId($db);
    }

    public async function ids(?string $queue = null): Awaitable<vec<string>> {
        $rows = (
            await $this->getTable()->execute(
                Sql::raw('SELECT id FROM ')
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
            $row ==> (string)\Hacklar\Value::scalar($row['id'] ?? null),
        );
    }

    public async function all(): Awaitable<vec<FailedJob>> {
        $rows = (
            await $this->getTable()->execute(
                Sql::raw(
                    'SELECT id, connection, queue, payload, exception, failed_at FROM ',
                )
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' ORDER BY id DESC')),
            )
        )['rows'];
        return Vec\map($rows, $row ==> FailedJob::fromRecord($row, 'id'));
    }

    public async function find(string $id): Awaitable<?FailedJob> {
        $row = (
            await $this->getTable()->execute(
                Sql::raw(
                    'SELECT id, connection, queue, payload, exception, failed_at FROM ',
                )
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::compare('id', Comparison::EQ, $id)),
            )
        )['rows'][0] ??
            null;
        return $row is null ? null : FailedJob::fromRecord($row, 'id');
    }

    public async function forget(string $id): Awaitable<bool> {
        return
            await $this->delete(vec[Sql::compare('id', Comparison::EQ, $id)]) >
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
