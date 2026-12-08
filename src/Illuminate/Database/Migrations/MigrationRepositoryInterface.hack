namespace Illuminate\Database\Migrations;

// A ledger row: the migration's ID and the batch it ran in.
type MigrationRecord = shape('migration' => string, 'batch' => int);

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications may keep the ledger elsewhere. */
interface MigrationRepositoryInterface {
    // The IDs of the migrations that have run, by batch and then ID.
    public function getRan(): Awaitable<vec<string>>;
    // The last $steps migrations, newest first.
    public function getMigrations(int $steps): Awaitable<vec<MigrationRecord>>;
    public function getMigrationsByBatch(
        int $batch,
    ): Awaitable<vec<MigrationRecord>>;
    // The migrations of the last batch, newest first.
    public function getLast(): Awaitable<vec<MigrationRecord>>;
    // Each ran migration's batch, keyed by ID.
    public function getMigrationBatches(): Awaitable<dict<string, int>>;
    public function log(string $file, int $batch): Awaitable<void>;
    public function delete(MigrationRecord $migration): Awaitable<void>;
    public function getNextBatchNumber(): Awaitable<int>;
    public function createRepository(): Awaitable<void>;
    public function repositoryExists(): Awaitable<bool>;
    public function deleteRepository(): Awaitable<void>;
    public function setSource(?string $name): void;
}
