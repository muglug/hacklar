namespace Illuminate\Database\Schema;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Database\Connection;

type SchemaTable = shape(
    'name' => string,
    'schema' => ?string,
    'schema_qualified_name' => string,
    'size' => ?int,
    'comment' => ?string,
    'collation' => ?string,
    'engine' => ?string,
);
type SchemaView = shape(
    'name' => string,
    'schema' => ?string,
    'schema_qualified_name' => string,
    'definition' => string,
);
type SchemaColumn = shape(
    'name' => string,
    'type_name' => string,
    'type' => string,
    'collation' => ?string,
    'nullable' => bool,
    'default' => ?string,
    'auto_increment' => bool,
    'comment' => ?string,
    'generation' => ?shape('type' => string, 'expression' => ?string),
);
type SchemaIndex = shape(
    'name' => string,
    'columns' => vec<string>,
    'type' => ?string,
    'unique' => bool,
    'primary' => bool,
);
type SchemaForeignKey = shape(
    'name' => ?string,
    'columns' => vec<string>,
    'foreign_schema' => ?string,
    'foreign_table' => string,
    'foreign_columns' => vec<string>,
    'on_update' => string,
    'on_delete' => string,
);
type BlueprintCallback = (function(Blueprint): void);
type BlueprintResolver = (function(
    Connection,
    string,
    ?BlueprintCallback,
): Blueprint);

/**
 * Laravel's schema builder. Every method that touches the database is
 * async. Introspection returns typed shapes. The table prefix is the schema
 * grammar's. The blueprint resolver receives the connection as Laravel's
 * does, though blueprints are built from the connection's schema grammar.
 * Macros, PostgreSQL extensions and user-defined types are not ported.
 */
<<__Sealed(MySqlBuilder::class, SQLiteBuilder::class)>>
class Builder {
    protected Grammars\Grammar $grammar;
    protected ?BlueprintResolver $resolver = null;

    public static int $defaultStringLength = 255;
    public static ?int $defaultTimePrecision = 0;
    public static string $defaultMorphKeyType = 'int';

    // Laravel reads the table prefix from the connection; here it is on
    // the grammar, so a builder may be given a configured grammar.
    public function __construct(
        protected Connection $connection,
        ?Grammars\Grammar $grammar = null,
    ) {
        $this->grammar = $grammar ?? $connection->getSchemaGrammar();
    }

    public static function defaultStringLength(int $length): void {
        static::$defaultStringLength = $length;
    }

    public static function defaultTimePrecision(?int $precision): void {
        static::$defaultTimePrecision = $precision;
    }

    public static function defaultMorphKeyType(string $type): void {
        if (!C\contains(vec['int', 'uuid', 'ulid'], $type))
            throw new \InvalidArgumentException(
                "Morph key type must be 'int', 'uuid', or 'ulid'.",
            );
        static::$defaultMorphKeyType = $type;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function morphUsingUuids(): void {
        static::defaultMorphKeyType('uuid');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function morphUsingUlids(): void {
        static::defaultMorphKeyType('ulid');
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function createDatabase(string $name): Awaitable<bool> {
        return $this->connection
            ->statement($this->grammar->compileCreateDatabase($name));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dropDatabaseIfExists(string $name): Awaitable<bool> {
        return $this->connection
            ->statement($this->grammar->compileDropDatabaseIfExists($name));
    }

    public async function getSchemas(
    ): Awaitable<vec<\Illuminate\Database\Query\Processors\SchemaListing>> {
        return $this->connection->getPostProcessor()->processSchemas(
            await $this->connection
                ->selectFromWriteConnection($this->grammar->compileSchemas()),
        );
    }

    public async function hasTable(string $table): Awaitable<bool> {
        list($schema, $table) = $this->parseSchemaAndTable($table);
        $table = $this->grammar->getTablePrefix().$table;
        $sql = $this->grammar->compileTableExists($schema, $table);
        if ($sql is nonnull) {
            $exists = await $this->connection->scalar($sql);
            return $exists is nonnull &&
                (int)\Hacklar\Value::number($exists) !== 0;
        }
        foreach (await $this->getTables($schema) as $value) {
            if (Str\lowercase($table) === Str\lowercase($value['name']))
                return true;
        }
        return false;
    }

    public async function hasView(string $view): Awaitable<bool> {
        list($schema, $view) = $this->parseSchemaAndTable($view);
        $view = $this->grammar->getTablePrefix().$view;
        foreach (await $this->getViews($schema) as $value) {
            if (Str\lowercase($view) === Str\lowercase($value['name']))
                return true;
        }
        return false;
    }

    public async function getTables(
        ?string $schema = null,
    ): Awaitable<vec<SchemaTable>> {
        return $this->connection->getPostProcessor()->processTables(
            await $this->connection->selectFromWriteConnection(
                $this->grammar->compileTables($schema),
            ),
        );
    }

    public async function getTableListing(
        ?string $schema = null,
        bool $schemaQualified = true,
    ): Awaitable<vec<string>> {
        return Vec\map(
            await $this->getTables($schema),
            $table ==> $schemaQualified
                ? $table['schema_qualified_name']
                : $table['name'],
        );
    }

    public async function getViews(
        ?string $schema = null,
    ): Awaitable<vec<SchemaView>> {
        return $this->connection->getPostProcessor()->processViews(
            await $this->connection->selectFromWriteConnection(
                $this->grammar->compileViews($schema),
            ),
        );
    }

    public async function hasColumn(
        string $table,
        string $column,
    ): Awaitable<bool> {
        return C\contains(
            Vec\map(
                await $this->getColumnListing($table),
                $c ==> Str\lowercase($c),
            ),
            Str\lowercase($column),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function hasColumns(
        string $table,
        vec<string> $columns,
    ): Awaitable<bool> {
        $tableColumns = Vec\map(
            await $this->getColumnListing($table),
            $c ==> Str\lowercase($c),
        );
        return C\every(
            $columns,
            $column ==> C\contains($tableColumns, Str\lowercase($column)),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function whenTableHasColumn(
        string $table,
        string $column,
        BlueprintCallback $callback,
    ): Awaitable<void> {
        if (await $this->hasColumn($table, $column))
            await $this->table($table, $callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function whenTableDoesntHaveColumn(
        string $table,
        string $column,
        BlueprintCallback $callback,
    ): Awaitable<void> {
        if (!await $this->hasColumn($table, $column))
            await $this->table($table, $callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function whenTableHasIndex(
        string $table,
        \HackCompat\Database\SchemaColumns $index,
        BlueprintCallback $callback,
        ?string $type = null,
    ): Awaitable<void> {
        if (await $this->hasIndex($table, $index, $type))
            await $this->table($table, $callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function whenTableDoesntHaveIndex(
        string $table,
        \HackCompat\Database\SchemaColumns $index,
        BlueprintCallback $callback,
        ?string $type = null,
    ): Awaitable<void> {
        if (!await $this->hasIndex($table, $index, $type))
            await $this->table($table, $callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getColumnType(
        string $table,
        string $column,
        bool $fullDefinition = false,
    ): Awaitable<string> {
        foreach (await $this->getColumns($table) as $value) {
            if (Str\lowercase($value['name']) === Str\lowercase($column))
                return $fullDefinition ? $value['type'] : $value['type_name'];
        }
        throw new \InvalidArgumentException(
            "There is no column with name '".$column."' on table '".$table."'.",
        );
    }

    public async function getColumnListing(
        string $table,
    ): Awaitable<vec<string>> {
        return Vec\map(await $this->getColumns($table), $c ==> $c['name']);
    }

    // The named column, or null (Laravel returns an empty array).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getColumn(
        string $table,
        string $column,
    ): Awaitable<?SchemaColumn> {
        foreach (await $this->getColumns($table) as $value) {
            if (Str\lowercase($value['name']) === Str\lowercase($column))
                return $value;
        }
        return null;
    }

    public async function getColumns(
        string $table,
    ): Awaitable<vec<SchemaColumn>> {
        list($schema, $table) = $this->parseSchemaAndTable($table);
        $table = $this->grammar->getTablePrefix().$table;
        return $this->connection->getPostProcessor()->processColumns(
            await $this->connection->selectFromWriteConnection(
                $this->grammar->compileColumns($schema, $table),
            ),
        );
    }

    public async function getIndexes(
        string $table,
    ): Awaitable<vec<SchemaIndex>> {
        list($schema, $table) = $this->parseSchemaAndTable($table);
        $table = $this->grammar->getTablePrefix().$table;
        return $this->connection->getPostProcessor()->processIndexes(
            await $this->connection->selectFromWriteConnection(
                $this->grammar->compileIndexes($schema, $table),
            ),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getIndexListing(
        string $table,
    ): Awaitable<vec<string>> {
        return Vec\map(await $this->getIndexes($table), $i ==> $i['name']);
    }

    // An index by name, or by its exact column list.
    public async function hasIndex(
        string $table,
        \HackCompat\Database\SchemaColumns $index,
        ?string $type = null,
    ): Awaitable<bool> {
        $type = $type is null ? null : Str\lowercase($type);
        $index = $index is string ? Str\lowercase($index) : $index;
        foreach (await $this->getIndexes($table) as $value) {
            $typeMatches = $type is null ||
                ($type === 'primary' && $value['primary']) ||
                ($type === 'unique' && $value['unique']) ||
                $type === $value['type'];
            $matches = $index is string
                ? $value['name'] === $index
                : $value['columns'] === $index;
            if ($matches && $typeMatches) return true;
        }
        return false;
    }

    public async function hasForeignKey(
        string $table,
        \HackCompat\Database\SchemaColumns $foreignKey,
    ): Awaitable<bool> {
        foreach (await $this->getForeignKeys($table) as $value) {
            $matches = $foreignKey is string
                ? $value['name'] === $foreignKey
                : $value['columns'] === $foreignKey;
            if ($matches) return true;
        }
        return false;
    }

    public async function getForeignKeys(
        string $table,
    ): Awaitable<vec<SchemaForeignKey>> {
        list($schema, $table) = $this->parseSchemaAndTable($table);
        $table = $this->grammar->getTablePrefix().$table;
        return $this->connection->getPostProcessor()->processForeignKeys(
            await $this->connection->selectFromWriteConnection(
                $this->grammar->compileForeignKeys($schema, $table),
            ),
        );
    }

    public function table(
        string $table,
        BlueprintCallback $callback,
    ): Awaitable<void> {
        return $this->build($this->createBlueprint($table, $callback));
    }

    public function create(
        string $table,
        BlueprintCallback $callback,
    ): Awaitable<void> {
        $blueprint = $this->createBlueprint($table);
        $blueprint->create();
        $callback($blueprint);
        return $this->build($blueprint);
    }

    public function drop(string $table): Awaitable<void> {
        $blueprint = $this->createBlueprint($table);
        $blueprint->drop();
        return $this->build($blueprint);
    }

    public function dropIfExists(string $table): Awaitable<void> {
        $blueprint = $this->createBlueprint($table);
        $blueprint->dropIfExists();
        return $this->build($blueprint);
    }

    public function dropColumns(
        string $table,
        \HackCompat\Database\SchemaColumns $columns,
    ): Awaitable<void> {
        return $this->table($table, $blueprint ==> {
            $blueprint->dropColumn($columns);
        });
    }

    public async function dropAllTables(): Awaitable<void> {
        throw new \LogicException(
            'This database driver does not support dropping all tables.',
        );
    }

    public async function dropAllViews(): Awaitable<void> {
        throw new \LogicException(
            'This database driver does not support dropping all views.',
        );
    }

    // PostgreSQL's user-defined types. The SQLite and MySQL grammars throw,
    // as Laravel's do; the rows are returned as the driver reports them.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTypes(
        ?string $schema = null,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        return $this->connection
            ->selectFromWriteConnection($this->grammar->compileTypes($schema));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dropAllTypes(): Awaitable<void> {
        throw new \LogicException(
            'This database driver does not support dropping all types.',
        );
    }

    // Extensions are PostgreSQL's, which this port has no driver for.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ensureVectorExtensionExists(
        ?string $schema = null,
    ): Awaitable<void> {
        return $this->ensureExtensionExists('vector', $schema);
    }

    public async function ensureExtensionExists(
        string $_name,
        ?string $_schema = null,
    ): Awaitable<void> {
        throw
            new \RuntimeException('Extensions are only supported by Postgres.');
    }

    public function rename(string $from, string $to): Awaitable<void> {
        $blueprint = $this->createBlueprint($from);
        $blueprint->rename($to);
        return $this->build($blueprint);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function enableForeignKeyConstraints(): Awaitable<bool> {
        return $this->connection
            ->statement($this->grammar->compileEnableForeignKeyConstraints());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function disableForeignKeyConstraints(): Awaitable<bool> {
        return $this->connection
            ->statement($this->grammar->compileDisableForeignKeyConstraints());
    }

    public async function withoutForeignKeyConstraints<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        await $this->disableForeignKeyConstraints();
        try {
            return await $callback();
        } finally {
            await $this->enableForeignKeyConstraints();
        }
    }

    protected function build(Blueprint $blueprint): Awaitable<void> {
        return $blueprint->build($this->connection);
    }

    protected function createBlueprint(
        string $table,
        ?BlueprintCallback $callback = null,
    ): Blueprint {
        $resolver = $this->resolver;
        if ($resolver is nonnull)
            return $resolver($this->connection, $table, $callback);
        return new Blueprint($this->grammar, $table, $callback);
    }

    public async function getCurrentSchemaListing(): Awaitable<?vec<string>> {
        return null;
    }

    public async function getCurrentSchemaName(): Awaitable<?string> {
        $listing = await $this->getCurrentSchemaListing();
        return $listing is null ? null : C\first($listing);
    }

    // The schema and table of a "schema.table" reference; Laravel's
    // $withDefaultSchema also takes true for the current schema.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function parseSchemaAndTable(
        string $reference,
        ?string $withDefaultSchema = null,
    ): (?string, string) {
        $segments = Str\split($reference, '.');
        if (C\count($segments) > 2)
            throw new \InvalidArgumentException(
                'Using three-part references is not supported, you may use `Schema::connection(\''.
                $segments[0].
                '\')` instead.',
            );
        return C\count($segments) === 2
            ? tuple($segments[0], $segments[1])
            : tuple($withDefaultSchema, $segments[0]);
    }

    public function getConnection(): Connection {
        return $this->connection;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function blueprintResolver(BlueprintResolver $resolver): void {
        $this->resolver = $resolver;
    }
}
