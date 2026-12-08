namespace Illuminate\Database\Schema;

use namespace HH\Lib\{File, Regex, Str, Vec};
use type Illuminate\Database\Connection;

/**
 * Laravel's schema state, which dumps a database's schema to a file and
 * loads it back. Laravel shells out to mysqldump, mysql or sqlite3; this
 * port reads the schema through the connection (sqlite_master, SHOW CREATE
 * TABLE) and writes one statement per line group, each ending in ";\n",
 * followed by INSERT statements for the migration table's rows. SQLite's
 * load() runs those statements through the connection with
 * Sql::fromSqliteSchemaDump(), so it reads only dumps this class wrote.
 * Native MySQL queries are built only from literal formats, so a MySQL
 * dump is loaded with the mysql client. The migration table is this
 * project's ledger, lara_migrations.
 */
abstract class SchemaState {
    protected ?string $migrationTable = 'lara_migrations';
    protected (function(string): void) $output;

    public function __construct(protected Connection $connection) {
        $this->output = (string $_line) ==> {};
    }

    abstract public function dump(
        Connection $connection,
        string $path,
    ): Awaitable<void>;

    abstract public function load(string $path): Awaitable<void>;

    public async function hasMigrationTable(): Awaitable<bool> {
        $table = $this->migrationTable;
        if ($table is null) return false;
        return await $this->connection->getSchemaBuilder()->hasTable($table);
    }

    protected function getMigrationTable(): string {
        return $this->connection->getSchemaGrammar()->getTablePrefix().
            ($this->migrationTable ?? '');
    }

    public function withMigrationTable(?string $table): this {
        $this->migrationTable = $table;
        return $this;
    }

    public function handleOutputUsing((function(string): void) $output): this {
        $this->output = $output;
        return $this;
    }

    // Writes the statements to the file, each followed by ";\n".
    protected static async function writeStatements(
        string $path,
        vec<string> $statements,
    ): Awaitable<void> {
        $file = File\open_write_only($path, File\WriteMode::TRUNCATE);
        try {
            await $file->writeAllAsync(Str\join(
                Vec\map($statements, $statement ==> Str\trim($statement).";\n"),
                '',
            ));
        } finally {
            $file->close();
        }
    }

    // The statements of a dump file this class wrote.
    protected static async function readStatements(
        string $path,
    ): Awaitable<vec<string>> {
        $file = File\open_read_only($path);
        try {
            $contents = await $file->readAllAsync();
        } finally {
            $file->close();
        }
        return Vec\filter(
            Vec\map(
                Regex\split($contents, re"/;\r?\n/"),
                $statement ==> Str\trim($statement),
            ),
            $statement ==> $statement !== '',
        );
    }

    // Runs each statement of the dump file.
    protected async function loadStatements(string $path): Awaitable<void> {
        foreach (await self::readStatements($path) as $statement)
            await $this->connection
                ->statement(\Hacklar\Sql::fromSqliteSchemaDump($statement));
    }

    // INSERT statements restoring the migration table's rows.
    protected async function migrationData(): Awaitable<vec<string>> {
        if (!await $this->hasMigrationTable()) return vec[];
        $table = $this->getMigrationTable();
        $rows = await $this->connection->select(
            \Hacklar\Sql::raw('select * from ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' order by id')),
        );
        return Vec\map($rows, $row ==> {
            $columns = Vec\keys($row);
            foreach ($columns as $column)
                invariant(
                    Regex\matches($column, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
                    'Invalid migration table column %s',
                    $column,
                );
            return 'INSERT INTO '.
                $table.
                ' ('.
                Str\join($columns, ', ').
                ') VALUES ('.
                Str\join(
                    Vec\map($row, $value ==> $this->connection->escape($value)),
                    ', ',
                ).
                ')';
        });
    }

    protected function emit(string $line): void {
        $output = $this->output;
        $output($line);
    }

}
