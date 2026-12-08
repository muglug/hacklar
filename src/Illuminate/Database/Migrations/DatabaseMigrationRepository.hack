namespace Illuminate\Database\Migrations;

use namespace HH\Lib\Vec;
use type Hacklar\Sql;

/**
 * Laravel's migration ledger in a database table. Laravel resolves the
 * connection by name through a resolver; this repository holds the
 * connection itself, as resolvers here return executors without a schema
 * builder, and setSource() only records the name. The ledger table keeps
 * this project's columns: the migration ID in `id` (Laravel's `migration`)
 * and its `batch`. createRepository() adds the batch column to a ledger
 * created before batches were recorded, with existing rows in batch 1.
 */
final class DatabaseMigrationRepository
    implements MigrationRepositoryInterface {
    protected ?string $connectionName = null;
    private ?bool $batched = null;

    public function __construct(
        protected \Illuminate\Database\Connection $connection,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected string $table = 'lara_migrations',
    ) {}

    public async function getRan(): Awaitable<vec<string>> {
        return Vec\map(
            await $this->select(Sql::raw(' ORDER BY batch ASC, id ASC')),
            $record ==> $record['migration'],
        );
    }

    public function getMigrations(int $steps): Awaitable<vec<MigrationRecord>> {
        return $this->select(
            Sql::raw(' WHERE batch >= 1 ORDER BY batch DESC, id DESC LIMIT ')
                ->then(Sql::integer($steps)),
        );
    }

    public function getMigrationsByBatch(
        int $batch,
    ): Awaitable<vec<MigrationRecord>> {
        return $this->select(
            Sql::raw(' WHERE batch = ')->then(Sql::value($batch))
                ->then(Sql::raw(' ORDER BY id DESC')),
        );
    }

    public async function getLast(): Awaitable<vec<MigrationRecord>> {
        return await $this->getMigrationsByBatch(
            await $this->getLastBatchNumber(),
        );
    }

    public async function getMigrationBatches(): Awaitable<dict<string, int>> {
        $batches = dict[];
        foreach (
            await $this->select(Sql::raw(' ORDER BY batch ASC, id ASC')) as
                $record
        )
            $batches[$record['migration']] = $record['batch'];
        return $batches;
    }

    public async function log(string $file, int $batch): Awaitable<void> {
        await $this->connection->insert(
            Sql::raw('INSERT INTO ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' (id, batch) VALUES ('))
                ->then(Sql::value($file))
                ->then(Sql::raw(', '))
                ->then(Sql::value($batch))
                ->then(Sql::raw(')')),
        );
    }

    public async function delete(MigrationRecord $migration): Awaitable<void> {
        await $this->connection->delete(
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($migration['migration'])),
        );
    }

    public async function getNextBatchNumber(): Awaitable<int> {
        return (await $this->getLastBatchNumber()) + 1;
    }

    public async function getLastBatchNumber(): Awaitable<int> {
        $max = await $this->connection->scalar(
            Sql::raw('SELECT MAX(batch) FROM ')->then(
                Sql::identifier($this->table),
            ),
        );
        return $max is null ? 0 : \Hacklar\Value::integer($max);
    }

    public async function createRepository(): Awaitable<void> {
        await $this->connection->statement(
            Sql::raw('CREATE TABLE IF NOT EXISTS ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(
                    ' (id VARCHAR(190) PRIMARY KEY, batch INTEGER NOT NULL DEFAULT 1)',
                )),
        );
        $schema = $this->connection->getSchemaBuilder();
        if (!await $schema->hasColumn($this->table, 'batch'))
            await $this->connection->statement(
                Sql::raw('ALTER TABLE ')->then(Sql::identifier($this->table))
                    ->then(Sql::raw(
                        ' ADD COLUMN batch INTEGER NOT NULL DEFAULT 1',
                    )),
            );
        $this->batched = true;
    }

    public function repositoryExists(): Awaitable<bool> {
        return $this->connection->getSchemaBuilder()->hasTable($this->table);
    }

    public async function deleteRepository(): Awaitable<void> {
        await $this->connection->getSchemaBuilder()->drop($this->table);
        $this->batched = null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnection(): \Illuminate\Database\Connection {
        return $this->connection;
    }

    public function setSource(?string $name): void {
        $this->connectionName = $name;
    }

    // The name setSource() recorded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSource(): ?string {
        return $this->connectionName;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTable(): string {
        return $this->table;
    }

    // A ledger from before batches were recorded reads as batch 1 until
    // createRepository() adds the column.
    private async function select(Sql $tail): Awaitable<vec<MigrationRecord>> {
        $batched = $this->batched;
        if ($batched is null) {
            $batched = await $this->connection
                ->getSchemaBuilder()
                ->hasColumn($this->table, 'batch');
            $this->batched = $batched;
        }
        $from = $batched
            ? Sql::raw('SELECT id, batch FROM ')
            : Sql::raw('SELECT id, 1 AS batch FROM ');
        $rows = await $this->connection
            ->select($from->then(Sql::identifier($this->table))->then($tail));
        return Vec\map(
            $rows,
            $row ==> shape(
                'migration' => ($row['id'] ?? null) as string,
                'batch' => \Hacklar\Value::integer($row['batch'] ?? 1),
            ),
        );
    }
}
