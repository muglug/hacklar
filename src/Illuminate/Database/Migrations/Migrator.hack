namespace Illuminate\Database\Migrations;

use namespace HH\Lib\{C, Dict, Math, Str, Vec};
use type Illuminate\Contracts\Database\Events\MigrationEvent;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Events\{
    MigrationEnded,
    MigrationFailed,
    MigrationSkipped,
    MigrationStarted,
    MigrationsEnded,
    MigrationsStarted,
    NoPendingMigrations,
};
use type Illuminate\Events\Dispatcher;

// Laravel's migrator options: pretend, step (a count for rollbacks; any
// positive value gives each migrated file its own batch) and batch.
type MigratorOptions = shape(
    ?'pretend' => bool,
    ?'step' => int,
    ?'batch' => int,
);

/**
 * Laravel's migrator over this project's migration manifest. Laravel finds
 * migration files on paths, requires them and resolves their classes; here
 * bin/migration generates a manifest of \HackCompat\Migration records at
 * build time, and callers pass those records where Laravel passes paths.
 * So runPending(), rollback() and reset() take the manifest, and runPending()
 * picks the pending records itself, under the migration lock. run() and
 * status() are static shortcuts over a DatabaseMigrationRepository.
 *
 * A record's 'statements' are its up() and its optional 'down' statements
 * its down(); 'should_run' is Laravel's Migration::shouldRun(). Laravel runs
 * each migration in its own transaction where the grammar allows; here a
 * SQLite run holds one BEGIN IMMEDIATE transaction for the whole run, and a
 * MySQL run holds a database-specific advisory lock, so concurrent migrators
 * apply each migration once. The output is plain text in the shape of
 * Laravel's console components, without colour.
 *
 * path() registers manifest records where Laravel registers a path, so
 * packages can add theirs (ServiceProvider::loadMigrationsFrom()), and
 * getMigrationFiles() merges them with the records given. setConnection()
 * and usingConnection() switch to a named connection, the write side from
 * the bound DatabaseManager unless resolveConnectionsUsing() set a
 * resolver. Laravel's file loading (requireFiles(), resolvePath(),
 * getFilesystem()) and the PostgreSQL direct connection are left out.
 */
final class Migrator {
    protected ?\Illuminate\Console\OutputStyle $output = null;
    protected static keyset<string> $withoutMigrations = keyset[];
    protected static ?(function(?string): Connection)
        $connectionResolverCallback = null;
    // The manifest records registered with path().
    protected vec<\HackCompat\Migration> $paths = vec[];
    // The name setConnection() chose, or null for the given connection.
    protected ?string $connectionName = null;
    private ?Connection $defaultConnection = null;

    public function __construct(
        protected MigrationRepositoryInterface $repository,
        protected Connection $connection,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<MigrationEvent> $events = null,
    ) {}

    // Runs the pending migrations on $db and returns their IDs.
    public static function run(
        Connection $db,
        vec<\HackCompat\Migration> $migrations,
    ): Awaitable<vec<string>> {
        return (new Migrator(new DatabaseMigrationRepository($db), $db))
            ->runPending($migrations);
    }

    // Whether each migration has run, keyed by ID in manifest order.
    public static async function status(
        Connection $db,
        vec<\HackCompat\Migration> $migrations,
    ): Awaitable<dict<string, bool>> {
        $migrator = new Migrator(new DatabaseMigrationRepository($db), $db);
        $ran = keyset(await $migrator->getRan());
        return Dict\pull(
            $migrations,
            $migration ==> C\contains_key($ran, $migration['id']),
            $migration ==> $migration['id'],
        );
    }

    // The IDs that have run, or none before the ledger exists.
    public async function getRan(): Awaitable<vec<string>> {
        if (!await $this->repository->repositoryExists()) return vec[];
        return await $this->repository->getRan();
    }

    // The records in $migrations that have not run, in manifest order.
    protected async function pendingMigrations(
        vec<\HackCompat\Migration> $migrations,
    ): Awaitable<vec<\HackCompat\Migration>> {
        $ran = keyset(await $this->getRan());
        return Vec\filter(
            $migrations,
            $migration ==> !C\contains_key($ran, $migration['id']) &&
                !C\contains_key(
                    keyset($this->migrationsToSkip()),
                    $migration['id'],
                ),
        );
    }

    // Runs the pending migrations of $migrations and returns their IDs.
    public function runPending(
        vec<\HackCompat\Migration> $migrations,
        MigratorOptions $options = shape(),
    ): Awaitable<vec<string>> {
        return $this->locked(
            $options,
            async () ==> {
                $pending = await $this->pendingMigrations($migrations);
                if (C\is_empty($pending)) {
                    await $this->fireMigrationEvent(
                        new NoPendingMigrations('up'),
                    );
                    await $this->info('Nothing to migrate');
                    return vec[];
                }
                $batch = 1;
                if (await $this->repository->repositoryExists())
                    $batch = await $this->repository->getNextBatchNumber();
                $pretend = $options['pretend'] ?? false;
                $step = ($options['step'] ?? 0) > 0;
                await $this->fireMigrationEvent(
                    new MigrationsStarted('up', self::optionsDict($options)),
                );
                await $this->info('Running migrations.');
                $ran = vec[];
                foreach ($pending as $migration) {
                    await $this->runUp($migration, $batch, $pretend);
                    $ran[] = $migration['id'];
                    if ($step) $batch++;
                }
                await $this->fireMigrationEvent(
                    new MigrationsEnded('up', self::optionsDict($options)),
                );
                await $this->output?->writeln('');
                return $ran;
            },
        );
    }

    protected async function runUp(
        \HackCompat\Migration $migration,
        int $batch,
        bool $pretend,
    ): Awaitable<void> {
        $name = $migration['id'];
        if ($pretend) {
            await $this->pretendToRun($migration, 'up');
            return;
        }
        if ($this->shouldSkip($migration)) {
            await $this->fireMigrationEvent(new MigrationSkipped($name));
            await $this->task($name, async () ==> MigrationResult::Skipped);
            return;
        }
        await $this->task(
            $name,
            () ==> $this->runMigration($migration, 'up', $name),
        );
        await $this->repository->log($name, $batch);
    }

    // Rolls back the last batch, or the migrations the step or batch
    // option selects, and returns the IDs rolled back.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function rollback(
        vec<\HackCompat\Migration> $migrations,
        MigratorOptions $options = shape(),
    ): Awaitable<vec<string>> {
        return $this->locked(
            $options,
            async () ==> {
                $records = await $this->getMigrationsForRollback($options);
                if (C\is_empty($records)) {
                    await $this->fireMigrationEvent(
                        new NoPendingMigrations('down'),
                    );
                    await $this->info('Nothing to rollback.');
                    return vec[];
                }
                $rolledBack = await $this->rollbackMigrations(
                    $records,
                    $migrations,
                    $options,
                );
                await $this->output?->writeln('');
                return $rolledBack;
            },
        );
    }

    protected async function getMigrationsForRollback(
        MigratorOptions $options,
    ): Awaitable<vec<MigrationRecord>> {
        if (!await $this->repository->repositoryExists()) return vec[];
        $steps = $options['step'] ?? 0;
        if ($steps > 0) return await $this->repository->getMigrations($steps);
        $batch = $options['batch'] ?? 0;
        if ($batch > 0)
            return await $this->repository->getMigrationsByBatch($batch);
        return await $this->repository->getLast();
    }

    protected async function rollbackMigrations(
        vec<MigrationRecord> $records,
        vec<\HackCompat\Migration> $migrations,
        MigratorOptions $options,
    ): Awaitable<vec<string>> {
        $byId = Dict\from_values($migrations, $migration ==> $migration['id']);
        $rolledBack = vec[];
        await $this->fireMigrationEvent(
            new MigrationsStarted('down', self::optionsDict($options)),
        );
        await $this->info('Rolling back migrations.');
        foreach ($records as $record) {
            $migration = $byId[$record['migration']] ?? null;
            if ($migration is null) {
                await $this->twoColumnDetail(
                    $record['migration'],
                    'Migration not found',
                );
                continue;
            }
            $rolledBack[] = $migration['id'];
            await $this->runDown(
                $migration,
                $record,
                $options['pretend'] ?? false,
            );
        }
        await $this->fireMigrationEvent(
            new MigrationsEnded('down', self::optionsDict($options)),
        );
        return $rolledBack;
    }

    // Rolls back every migration that has run, newest first.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function reset(
        vec<\HackCompat\Migration> $migrations,
        bool $pretend = false,
    ): Awaitable<vec<string>> {
        $options = shape('pretend' => $pretend);
        return $this->locked(
            $options,
            async () ==> {
                if (!await $this->repository->repositoryExists()) {
                    await $this->info('Nothing to rollback.');
                    return vec[];
                }
                $ran = Vec\reverse(await $this->repository->getRan());
                if (C\is_empty($ran)) {
                    await $this->info('Nothing to rollback.');
                    return vec[];
                }
                $rolledBack =
                    await $this->resetMigrations($ran, $migrations, $pretend);
                await $this->output?->writeln('');
                return $rolledBack;
            },
        );
    }

    // Rolls back the named migrations, in the order given.
    protected async function resetMigrations(
        vec<string> $ran,
        vec<\HackCompat\Migration> $migrations,
        bool $pretend = false,
    ): Awaitable<vec<string>> {
        $batches = await $this->repository->getMigrationBatches();
        $records = Vec\map(
            $ran,
            $id ==> shape('migration' => $id, 'batch' => $batches[$id] ?? 0),
        );
        return await $this->rollbackMigrations(
            $records,
            $migrations,
            shape('pretend' => $pretend),
        );
    }

    protected async function runDown(
        \HackCompat\Migration $migration,
        MigrationRecord $record,
        bool $pretend,
    ): Awaitable<void> {
        $name = $migration['id'];
        if ($pretend) {
            await $this->pretendToRun($migration, 'down');
            return;
        }
        await $this->task(
            $name,
            () ==> $this->runMigration($migration, 'down', $name),
        );
        await $this->repository->delete($record);
    }

    // Runs the migration's statements for $method ('up' or 'down').
    // A migration without down statements rolls back without events.
    protected async function runMigration(
        \HackCompat\Migration $migration,
        string $method,
        ?string $name = null,
    ): Awaitable<MigrationResult> {
        $statements = self::statementsFor($migration, $method);
        if ($statements is null) return MigrationResult::Success;
        try {
            await $this->fireMigrationEvent(
                new MigrationStarted($migration, $method, $name),
            );
            $startedAt = (float)\microtime(true);
            await $this->runMethod($this->connection, $migration, $method);
            $duration =
                Math\round(((float)\microtime(true) - $startedAt) * 1000.0, 2);
            await $this->fireMigrationEvent(
                new MigrationEnded($migration, $method, $name, $duration),
            );
        } catch (\Throwable $e) {
            await $this->fireMigrationEvent(
                new MigrationFailed($migration, $method, $name, $e),
            );
            throw $e;
        }
        return MigrationResult::Success;
    }

    // Runs the migration's up or down statements on $connection.
    protected async function runMethod(
        Connection $connection,
        \HackCompat\Migration $migration,
        string $method,
    ): Awaitable<void> {
        foreach (
            self::statementsFor($migration, $method) ?? vec[] as $statement
        )
            await $connection->statement($statement);
    }

    private static function optionsDict(
        MigratorOptions $options,
    ): dict<string, mixed> {
        $dict = dict[];
        foreach (Shapes::toDict($options) as $key => $value)
            $dict[(string)$key] = $value;
        return $dict;
    }

    private static function statementsFor(
        \HackCompat\Migration $migration,
        string $method,
    ): ?vec<\Hacklar\Sql> {
        return $method === 'up'
            ? $migration['statements']
            : ($migration['down'] ?? null);
    }

    protected async function pretendToRun(
        \HackCompat\Migration $migration,
        string $method,
    ): Awaitable<void> {
        await $this->twoColumnDetail($migration['id']);
        $queries = await $this->getQueries($migration, $method);
        foreach ($queries as $query)
            await $this->output?->writeln('  ⇂ '.$query['query']);
        await $this->output?->writeln('');
    }

    // The statements the migration's $method would run, without running
    // them.
    protected function getQueries(
        \HackCompat\Migration $migration,
        string $method,
    ): Awaitable<vec<\Illuminate\Database\QueryLogEntry>> {
        return $this->connection->pretend(async $db ==> {
            foreach (self::statementsFor($migration, $method) ?? vec[] as $sql)
                await $db->statement($sql);
        });
    }

    // Runs $work while this migrator holds the migration lock, after the
    // ledger exists; a pretended run takes no lock and changes nothing.
    protected async function locked<T>(
        MigratorOptions $options,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        if ($options['pretend'] ?? false) return await $work();
        $db = $this->connection;
        if ($db->dialect() === \Hacklar\Dialect::SQLITE) {
            return await $db->transaction(
                async $_ ==> {
                    await $this->repository->createRepository();
                    return await $work();
                },
                1,
                true,
            );
        }
        return await $db->withConnection(async $conn ==> {
            $lock = \Hacklar\Sql::raw('CONCAT(')
                ->then(\Hacklar\Sql::value('lara:migrate:'))
                ->then(\Hacklar\Sql::raw(', SHA1(DATABASE()))'));
            $locked = await $conn->execute(
                \Hacklar\Sql::raw('SELECT GET_LOCK(')->then($lock)
                    ->then(\Hacklar\Sql::raw(', 30) AS acquired')),
            );
            invariant(
                \Hacklar\Value::integer(
                    $locked['rows'][0]['acquired'] ?? null,
                ) ===
                    1,
                'Migration lock timed out',
            );
            try {
                await $this->repository->createRepository();
                return await $work();
            } finally {
                await $conn->execute(
                    \Hacklar\Sql::raw('SELECT RELEASE_LOCK(')->then($lock)
                        ->then(\Hacklar\Sql::raw(')')),
                );
            }
        });
    }

    // Whether the migration's shouldRun() declines it. Laravel resolves the
    // migration from its path; here the manifest record is passed.
    public function shouldSkip(\HackCompat\Migration $migration): bool {
        $shouldRun = $migration['should_run'] ?? null;
        return $shouldRun is nonnull && !$shouldRun();
    }

    // The migration's name: its file name without the extension. The
    // manifest's IDs are these names.
    public function getMigrationName(string $path): string {
        return Str\strip_suffix(\basename($path), '.hack');
    }

    // Migration IDs that runs leave out, as Laravel's withoutMigrations().
    public static function withoutMigrations(vec<string> $migrations): void {
        static::$withoutMigrations = keyset($migrations);
    }

    // The migration IDs withoutMigrations() leaves out.
    protected function migrationsToSkip(): vec<string> {
        return Vec\map(
            vec(static::$withoutMigrations),
            $migration ==> $this->getMigrationName($migration),
        );
    }

    // Laravel's getMigrationClass(): the class name of a migration file's
    // name, without its date prefix.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getMigrationClass(string $migrationName): string {
        return \Illuminate\Support\Str::studly(
            Str\join(Vec\drop(Str\split($migrationName, '_'), 4), '_'),
        );
    }

    // The manifest record with the migration's name, among the records
    // path() registered, as Laravel resolves a migration from its file.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolve(string $file): \HackCompat\Migration {
        $name = $this->getMigrationName($file);
        $migration = C\find($this->paths, $one ==> $one['id'] === $name);
        if ($migration is null)
            throw new \InvalidArgumentException(
                'Migration ['.$name.'] is not registered.',
            );
        return $migration;
    }

    // The records given and those path() registered, keyed by ID in ID
    // order, as Laravel keys migration files by name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getMigrationFiles(
        vec<\HackCompat\Migration> $migrations,
    ): dict<string, \HackCompat\Migration> {
        return Dict\sort_by_key(Dict\from_values(
            Vec\concat($this->paths, $migrations),
            $migration ==> $migration['id'],
        ));
    }

    // Registers manifest records, as Laravel registers a migration path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function path(vec<\HackCompat\Migration> $migrations): void {
        $known = keyset(Vec\map($this->paths, $one ==> $one['id']));
        foreach ($migrations as $migration)
            if (!C\contains_key($known, $migration['id']))
                $this->paths[] = $migration;
    }

    public function paths(): vec<\HackCompat\Migration> {
        return $this->paths;
    }

    // Laravel returns the connection name the migrator uses.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnection(): string {
        return $this->connectionName ?? $this->connection->getName();
    }

    // Switches to the named connection; null returns to the one the
    // migrator was given.
    public function setConnection(?string $name): void {
        $default = $this->defaultConnection ?? $this->connection;
        $this->defaultConnection = $default;
        $this->repository->setSource($name);
        $this->connectionName = $name;
        $this->connection =
            $name is null ? $default : $this->resolveConnection($name);
    }

    // Runs $callback on the named connection, then switches back.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function usingConnection<T>(
        ?string $name,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $previous = $this->connectionName;
        $previousConnection = $this->connection;
        $this->setConnection($name);
        try {
            return await $callback();
        } finally {
            $this->repository->setSource($previous);
            $this->connectionName = $previous;
            $this->connection = $previousConnection;
        }
    }

    // The named connection (the migrator's own when null), through the
    // resolveConnectionsUsing() callback or the bound DatabaseManager.
    public function resolveConnection(?string $connection = null): Connection {
        $resolver = static::$connectionResolverCallback;
        if ($resolver is nonnull)
            return $resolver($connection ?? $this->connectionName);
        if ($connection is null) return $this->connection;
        return \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Database\DatabaseManager>()
            ->connection($connection)
            ->writer();
    }

    // Sets how connection names are resolved; null restores the default.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolveConnectionsUsing(
        ?(function(?string): Connection) $callback,
    ): void {
        static::$connectionResolverCallback = $callback;
    }

    // The connection's schema grammar.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function getSchemaGrammar(
        Connection $connection,
    ): \Illuminate\Database\Schema\Grammars\Grammar {
        return $connection->getSchemaGrammar();
    }

    public function getRepository(): MigrationRepositoryInterface {
        return $this->repository;
    }

    public function repositoryExists(): Awaitable<bool> {
        return $this->repository->repositoryExists();
    }

    public async function hasRunAnyMigrations(): Awaitable<bool> {
        return !C\is_empty(await $this->getRan());
    }

    public function deleteRepository(): Awaitable<void> {
        return $this->repository->deleteRepository();
    }

    public function setOutput(\Illuminate\Console\OutputStyle $output): this {
        $this->output = $output;
        return $this;
    }

    public async function fireMigrationEvent(
        MigrationEvent $event,
    ): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull) await $events->dispatch($event);
    }

    // Laravel's Info component.
    protected async function info(string $message): Awaitable<void> {
        $output = $this->output;
        if ($output is nonnull)
            await \HackCompat\Console\Components::info($output, $message);
    }

    protected async function twoColumnDetail(
        string $first,
        ?string $second = null,
    ): Awaitable<void> {
        $output = $this->output;
        if ($output is nonnull)
            await \HackCompat\Console\Components::twoColumnDetail(
                $output,
                $first,
                $second,
            );
    }

    // Laravel's Task component: the task's name, its run time and result.
    protected async function task(
        string $description,
        (function(): Awaitable<MigrationResult>) $task,
    ): Awaitable<void> {
        $output = $this->output;
        if ($output is null) {
            await $task();
            return;
        }
        await \HackCompat\Console\Components::task(
            $output,
            $description,
            $task,
            $result ==>
                $result === MigrationResult::Skipped ? 'SKIPPED' : 'DONE',
        );
    }
}
