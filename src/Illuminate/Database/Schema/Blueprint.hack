namespace Illuminate\Database\Schema;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{SchemaColumns, SchemaCommand};
use type Illuminate\Database\GrammarValue;

// A queued blueprint command: a command, or (when altering a table) a
// column definition that becomes an add or change command.
case type BlueprintCommand = SchemaCommand | ColumnDefinition;

/**
 * Laravel's schema blueprint. Laravel's takes a Connection and reads the
 * grammar, table prefix and server version from it; this one takes the
 * schema grammar (Grammar::for($dialect)), so a manifest migration, which
 * receives only a \Hacklar\Dialect, can build its statements with toSql().
 * build() takes the connection to run them on. Grammars assume current
 * servers (MySQL 8.0.13+, SQLite 3.35+). SQLite's table rebuild for
 * altering columns, primary keys and foreign keys of an existing table
 * (Laravel's BlueprintState) needs a live connection and is not ported:
 * those commands throw on SQLite outside create(). Macros are not ported.
 * Raw SQL (rawColumn, rawIndex, computed, storedAs, virtualAs) takes an
 * Expression rather than a string.
 */
final class Blueprint {
    protected vec<ColumnDefinition> $columns = vec[];
    protected vec<BlueprintCommand> $commands = vec[];
    public ?string $engine = null;
    public ?string $charset = null;
    public ?string $collation = null;
    public bool $temporary = false;
    public ?string $after = null;

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        protected Grammars\Grammar $grammar,
        protected string $table,
        ?(function(Blueprint): void) $callback = null,
        protected string $prefix = '',
    ) {
        if ($prefix === '') $this->prefix = $grammar->getTablePrefix();
        if ($callback is nonnull) $callback($this);
    }

    // Runs the blueprint's statements on the connection.
    public async function build(
        \Illuminate\Database\Connection $connection,
    ): Awaitable<void> {
        foreach ($this->toSql() as $statement)
            await $connection->statement($statement);
    }

    public function toSql(): vec<\Hacklar\Sql> {
        $this->addImpliedCommands();
        $statements = vec[];
        $this->ensureCommandsAreValid();
        foreach ($this->commands as $command) {
            if (!($command is SchemaCommand) || $command->shouldBeSkipped)
                continue;
            foreach ($this->grammar->compileCommand($this, $command) as $sql)
                $statements[] = $sql;
        }
        return $statements;
    }

    protected function ensureCommandsAreValid(): void {}

    protected function commandsNamed(vec<string> $names): vec<SchemaCommand> {
        $named = vec[];
        foreach ($this->commands as $command) {
            if ($command is SchemaCommand && C\contains($names, $command->name))
                $named[] = $command;
        }
        return $named;
    }

    protected function addImpliedCommands(): void {
        $this->addFluentIndexes();
        $this->addFluentCommands();
        if (!$this->creating()) {
            $this->commands = Vec\map(
                $this->commands,
                $command ==> {
                    if (!($command is ColumnDefinition)) return $command;
                    $alter = $this->createCommand(
                        $command->change ? 'change' : 'add',
                    );
                    $alter->column = $command;
                    return $alter;
                },
            );
            $this->addAlterCommands();
        }
    }

    protected function addFluentIndexes(): void {
        foreach ($this->columns as $column) {
            foreach (
                vec[
                    'primary',
                    'unique',
                    'index',
                    'fulltext',
                    'spatialIndex',
                    'vectorIndex',
                ] as $index
            ) {
                if (
                    $index === 'primary' &&
                    $column->autoIncrement &&
                    $column->change &&
                    $this->grammar is Grammars\MySqlGrammar
                ) {
                    break;
                }
                $value = self::indexFlag($column, $index);
                if ($value is null) continue;
                // Laravel's isset() also takes false outside a change, which
                // then adds the index under its generated name.
                if ($value === false && !$column->change) $value = true;
                $method = $index === 'index' && $column->type === 'vector'
                    ? 'vectorIndex'
                    : $index;
                if ($value is string) {
                    $this->fluentIndex($method, $column->name, $value);
                } else if ($value) {
                    $this->fluentIndex($method, $column->name, null);
                } else {
                    $this->fluentDropIndex($index, $column->name);
                }
                self::clearIndexFlag($column, $index);
                break;
            }
        }
    }

    private static function indexFlag(
        ColumnDefinition $column,
        string $index,
    ): ?\HackCompat\Database\IndexFlag {
        switch ($index) {
            case 'primary':
                return $column->primary;
            case 'unique':
                return $column->unique;
            case 'index':
                return $column->index;
            case 'fulltext':
                return $column->fulltext;
            case 'spatialIndex':
                return $column->spatialIndex;
            default:
                return $column->vectorIndex;
        }
    }

    private static function clearIndexFlag(
        ColumnDefinition $column,
        string $index,
    ): void {
        switch ($index) {
            case 'primary':
                $column->primary = null;
                break;
            case 'unique':
                $column->unique = null;
                break;
            case 'index':
                $column->index = null;
                break;
            case 'fulltext':
                $column->fulltext = null;
                break;
            case 'spatialIndex':
                $column->spatialIndex = null;
                break;
            default:
                $column->vectorIndex = null;
        }
    }

    private function fluentIndex(
        string $method,
        string $column,
        ?string $name,
    ): void {
        switch ($method) {
            case 'primary':
                $this->primary($column, $name);
                break;
            case 'unique':
                $this->unique($column, $name);
                break;
            case 'index':
                $this->index($column, $name);
                break;
            case 'fulltext':
                $this->fullText($column, $name);
                break;
            case 'spatialIndex':
                $this->spatialIndex($column, $name);
                break;
            default:
                $this->vectorIndex($column, $name);
        }
    }

    private function fluentDropIndex(string $index, string $column): void {
        switch ($index) {
            case 'primary':
                $this->dropPrimary(vec[$column]);
                break;
            case 'unique':
                $this->dropUnique(vec[$column]);
                break;
            case 'index':
                $this->dropIndex(vec[$column]);
                break;
            case 'fulltext':
                $this->dropFullText(vec[$column]);
                break;
            case 'spatialIndex':
                $this->dropSpatialIndex(vec[$column]);
                break;
            default:
                $this->dropVectorIndex(vec[$column]);
        }
    }

    public function addFluentCommands(): void {
        foreach ($this->columns as $column) {
            foreach ($this->grammar->getFluentCommands() as $commandName) {
                $this->addCommand($commandName)->column = $column;
            }
        }
    }

    public function addAlterCommands(): void {
        if (!($this->grammar is Grammars\SQLiteGrammar)) return;
        $alter = $this->grammar->getAlterCommands();
        foreach ($this->commands as $command) {
            // A foreign key dropped by name is refused by the grammar, as
            // Laravel's is, before any rebuild.
            if ($command is SchemaCommand && $command->name === 'dropForeign')
                $this->grammar->compileDropForeign($this, $command);
            if ($command is SchemaCommand && C\contains($alter, $command->name))
                throw new \RuntimeException(Str\format(
                    'SQLite needs a table rebuild for the %s command, which needs a live connection and is not supported.',
                    $command->name,
                ));
        }
    }

    public function creating(): bool {
        return C\any(
            $this->commands,
            $command ==>
                $command is SchemaCommand && $command->name === 'create',
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function create(): SchemaCommand {
        return $this->addCommand('create');
    }

    public function engine(string $engine): void {
        $this->engine = $engine;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function innoDb(): void {
        $this->engine('InnoDB');
    }

    public function charset(string $charset): void {
        $this->charset = $charset;
    }

    public function collation(string $collation): void {
        $this->collation = $collation;
    }

    public function temporary(): void {
        $this->temporary = true;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function drop(): SchemaCommand {
        return $this->addCommand('drop');
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropIfExists(): SchemaCommand {
        return $this->addCommand('dropIfExists');
    }

    public function dropColumn(
        SchemaColumns $columns,
        string ...$more
    ): SchemaCommand {
        $command = $this->addCommand('dropColumn');
        $command->columns =
            Vec\concat($columns is string ? vec[$columns] : $columns, $more);
        return $command;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function renameColumn(string $from, string $to): SchemaCommand {
        $command = $this->addCommand('renameColumn');
        $command->from = $from;
        $command->to = $to;
        return $command;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropPrimary(?SchemaColumns $index = null): IndexDefinition {
        return $this->dropIndexCommand('dropPrimary', 'primary', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropUnique(SchemaColumns $index): IndexDefinition {
        return $this->dropIndexCommand('dropUnique', 'unique', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropIndex(SchemaColumns $index): IndexDefinition {
        return $this->dropIndexCommand('dropIndex', 'index', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropFullText(SchemaColumns $index): IndexDefinition {
        return $this->dropIndexCommand('dropFullText', 'fulltext', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropSpatialIndex(SchemaColumns $index): IndexDefinition {
        return
            $this->dropIndexCommand('dropSpatialIndex', 'spatialIndex', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropVectorIndex(SchemaColumns $index): IndexDefinition {
        return
            $this->dropIndexCommand('dropVectorIndex', 'vectorIndex', $index);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dropForeign(SchemaColumns $index): IndexDefinition {
        return $this->dropIndexCommand('dropForeign', 'foreign', $index);
    }

    public function dropConstrainedForeignId(string $column): SchemaCommand {
        $this->dropForeign(vec[$column]);
        return $this->dropColumn($column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dropForeignIdFor<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $column = null,
    ): SchemaCommand {
        return $this->dropColumn($column ?? $model->getForeignKey());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dropConstrainedForeignIdFor<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $column = null,
    ): SchemaCommand {
        return
            $this->dropConstrainedForeignId($column ?? $model->getForeignKey());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function renameIndex(string $from, string $to): SchemaCommand {
        $command = $this->addCommand('renameIndex');
        $command->from = $from;
        $command->to = $to;
        return $command;
    }

    public function dropTimestamps(): void {
        $this->dropColumn('created_at', 'updated_at');
    }

    public function dropTimestampsTz(): void {
        $this->dropTimestamps();
    }

    public function dropSoftDeletes(string $column = 'deleted_at'): void {
        $this->dropColumn($column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dropSoftDeletesTz(string $column = 'deleted_at'): void {
        $this->dropSoftDeletes($column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dropRememberToken(): void {
        $this->dropColumn('remember_token');
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function dropMorphs(string $name, ?string $indexName = null): void {
        $this->dropIndex(
            $indexName ??
                $this->createIndexName(
                    'index',
                    vec[$name.'_type', $name.'_id'],
                ),
        );
        $this->dropColumn($name.'_type', $name.'_id');
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function rename(string $to): SchemaCommand {
        $command = $this->addCommand('rename');
        $command->to = $to;
        return $command;
    }

    public function primary(
        SchemaColumns $columns,
        ?string $name = null,
        ?string $algorithm = null,
    ): IndexDefinition {
        return $this->indexCommand('primary', $columns, $name, $algorithm);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function unique(
        SchemaColumns $columns,
        ?string $name = null,
        ?string $algorithm = null,
    ): IndexDefinition {
        return $this->indexCommand('unique', $columns, $name, $algorithm);
    }

    public function index(
        SchemaColumns $columns,
        ?string $name = null,
        ?string $algorithm = null,
    ): IndexDefinition {
        return $this->indexCommand('index', $columns, $name, $algorithm);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function fullText(
        SchemaColumns $columns,
        ?string $name = null,
        ?string $algorithm = null,
    ): IndexDefinition {
        return $this->indexCommand('fulltext', $columns, $name, $algorithm);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function spatialIndex(
        SchemaColumns $columns,
        ?string $name = null,
        ?string $operatorClass = null,
    ): IndexDefinition {
        return $this->indexCommand(
            'spatialIndex',
            $columns,
            $name,
            null,
            $operatorClass,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function vectorIndex(
        string $column,
        ?string $name = null,
    ): IndexDefinition {
        list($algorithm, $operatorClass) = $this->grammar
            is Grammars\MariaDbGrammar
            ? tuple(null, 'M=6 DISTANCE=cosine')
            : tuple('hnsw', 'vector_cosine_ops');
        return $this->indexCommand(
            'vectorIndex',
            $column,
            $name,
            $algorithm,
            $operatorClass,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function rawIndex(
        \Illuminate\Contracts\Database\Query\Expression $expression,
        string $name,
    ): IndexDefinition {
        $command = $this->indexCommand('index', vec[], $name);
        $command->columns = vec[$expression];
        return $command;
    }

    public function foreign(
        SchemaColumns $columns,
        ?string $name = null,
    ): ForeignKeyDefinition {
        $columns = $columns is string ? vec[$columns] : $columns;
        $command = new ForeignKeyDefinition('foreign');
        $command->index = $name ?? $this->createIndexName('foreign', $columns);
        $command->columns = Vec\map($columns, $column ==> $column);
        $this->commands[] = $command;
        return $command;
    }

    public function id(string $column = 'id'): ColumnDefinition {
        return $this->bigIncrements($column);
    }

    public function increments(string $column): ColumnDefinition {
        return $this->unsignedInteger($column, true);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function integerIncrements(string $column): ColumnDefinition {
        return $this->unsignedInteger($column, true);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tinyIncrements(string $column): ColumnDefinition {
        return $this->unsignedTinyInteger($column, true);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function smallIncrements(string $column): ColumnDefinition {
        return $this->unsignedSmallInteger($column, true);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function mediumIncrements(string $column): ColumnDefinition {
        return $this->unsignedMediumInteger($column, true);
    }

    public function bigIncrements(string $column): ColumnDefinition {
        return $this->unsignedBigInteger($column, true);
    }

    public function char(
        string $column,
        ?int $length = null,
    ): ColumnDefinition {
        $definition = $this->addColumn('char', $column);
        $definition->length = $length ?? Builder::$defaultStringLength;
        return $definition;
    }

    public function string(
        string $column,
        ?int $length = null,
    ): ColumnDefinition {
        $definition = $this->addColumn('string', $column);
        $definition->length = $length is null || $length === 0
            ? Builder::$defaultStringLength
            : $length;
        return $definition;
    }

    public function tinyText(string $column): ColumnDefinition {
        return $this->addColumn('tinyText', $column);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function text(string $column): ColumnDefinition {
        return $this->addColumn('text', $column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mediumText(string $column): ColumnDefinition {
        return $this->addColumn('mediumText', $column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function longText(string $column): ColumnDefinition {
        return $this->addColumn('longText', $column);
    }

    private function integerColumn(
        string $type,
        string $column,
        bool $autoIncrement,
        bool $unsigned,
    ): ColumnDefinition {
        $definition = $this->addColumn($type, $column);
        $definition->autoIncrement = $autoIncrement;
        $definition->unsigned = $unsigned;
        return $definition;
    }

    public function integer(
        string $column,
        bool $autoIncrement = false,
        bool $unsigned = false,
    ): ColumnDefinition {
        return
            $this->integerColumn('integer', $column, $autoIncrement, $unsigned);
    }

    public function tinyInteger(
        string $column,
        bool $autoIncrement = false,
        bool $unsigned = false,
    ): ColumnDefinition {
        return $this->integerColumn(
            'tinyInteger',
            $column,
            $autoIncrement,
            $unsigned,
        );
    }

    public function smallInteger(
        string $column,
        bool $autoIncrement = false,
        bool $unsigned = false,
    ): ColumnDefinition {
        return $this->integerColumn(
            'smallInteger',
            $column,
            $autoIncrement,
            $unsigned,
        );
    }

    public function mediumInteger(
        string $column,
        bool $autoIncrement = false,
        bool $unsigned = false,
    ): ColumnDefinition {
        return $this->integerColumn(
            'mediumInteger',
            $column,
            $autoIncrement,
            $unsigned,
        );
    }

    public function bigInteger(
        string $column,
        bool $autoIncrement = false,
        bool $unsigned = false,
    ): ColumnDefinition {
        return $this->integerColumn(
            'bigInteger',
            $column,
            $autoIncrement,
            $unsigned,
        );
    }

    public function unsignedInteger(
        string $column,
        bool $autoIncrement = false,
    ): ColumnDefinition {
        return $this->integer($column, $autoIncrement, true);
    }

    public function unsignedTinyInteger(
        string $column,
        bool $autoIncrement = false,
    ): ColumnDefinition {
        return $this->tinyInteger($column, $autoIncrement, true);
    }

    public function unsignedSmallInteger(
        string $column,
        bool $autoIncrement = false,
    ): ColumnDefinition {
        return $this->smallInteger($column, $autoIncrement, true);
    }

    public function unsignedMediumInteger(
        string $column,
        bool $autoIncrement = false,
    ): ColumnDefinition {
        return $this->mediumInteger($column, $autoIncrement, true);
    }

    public function unsignedBigInteger(
        string $column,
        bool $autoIncrement = false,
    ): ColumnDefinition {
        return $this->bigInteger($column, $autoIncrement, true);
    }

    public function foreignId(string $column): ForeignIdColumnDefinition {
        $definition =
            new ForeignIdColumnDefinition($this, 'bigInteger', $column);
        $definition->unsigned = true;
        $this->addColumnDefinition($definition);
        return $definition;
    }

    /**
     * A foreign key column for the model: an unsigned big integer for
     * integer keys, otherwise a UUID (this port has no HasUlids trait).
     */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function foreignIdFor<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $column = null,
    ): ForeignIdColumnDefinition {
        $column ??= $model->getForeignKey();
        $definition = C\contains(vec['int', 'integer'], $model->getKeyType())
            ? $this->foreignId($column)
            : $this->foreignUuid($column);
        return $definition->table($model->getTable())
            ->referencesModelColumn($model->getKeyName());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function foreignUuidFor<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $column = null,
    ): ForeignIdColumnDefinition {
        return $this->foreignUuid($column ?? $model->getForeignKey())
            ->table($model->getTable())
            ->referencesModelColumn($model->getKeyName());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function foreignUlidFor<TFields, TInsert, TUpdate, TModel, TRelations>(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        ?string $column = null,
    ): ForeignIdColumnDefinition {
        return $this->foreignUlid($column ?? $model->getForeignKey())
            ->table($model->getTable())
            ->referencesModelColumn($model->getKeyName());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function float(
        string $column,
        int $precision = 53,
    ): ColumnDefinition {
        $definition = $this->addColumn('float', $column);
        $definition->precision = $precision;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function double(string $column): ColumnDefinition {
        return $this->addColumn('double', $column);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function decimal(
        string $column,
        int $total = 8,
        int $places = 2,
    ): ColumnDefinition {
        $definition = $this->addColumn('decimal', $column);
        $definition->total = $total;
        $definition->places = $places;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function boolean(string $column): ColumnDefinition {
        return $this->addColumn('boolean', $column);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function enum(
        string $column,
        vec<string> $allowed,
    ): ColumnDefinition {
        $definition = $this->addColumn('enum', $column);
        $definition->allowed = $allowed;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function set(
        string $column,
        vec<string> $allowed,
    ): ColumnDefinition {
        $definition = $this->addColumn('set', $column);
        $definition->allowed = $allowed;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function json(string $column): ColumnDefinition {
        return $this->addColumn('json', $column);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function jsonb(string $column): ColumnDefinition {
        return $this->addColumn('jsonb', $column);
    }

    public function date(string $column): ColumnDefinition {
        return $this->addColumn('date', $column);
    }

    private function timeColumn(
        string $type,
        string $column,
        ?int $precision,
    ): ColumnDefinition {
        $definition = $this->addColumn($type, $column);
        $definition->precision = $precision ?? $this->defaultTimePrecision();
        return $definition;
    }

    public function dateTime(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('dateTime', $column, $precision);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dateTimeTz(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('dateTimeTz', $column, $precision);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function time(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('time', $column, $precision);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function timeTz(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('timeTz', $column, $precision);
    }

    public function timestamp(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('timestamp', $column, $precision);
    }

    public function timestampTz(
        string $column,
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timeColumn('timestampTz', $column, $precision);
    }

    // Laravel returns a Collection of the two columns.
    public function timestamps(?int $precision = null): vec<ColumnDefinition> {
        return vec[
            $this->timestamp('created_at', $precision)->nullable(),
            $this->timestamp('updated_at', $precision)->nullable(),
        ];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function nullableTimestamps(
        ?int $precision = null,
    ): vec<ColumnDefinition> {
        return $this->timestamps($precision);
    }

    public function timestampsTz(
        ?int $precision = null,
    ): vec<ColumnDefinition> {
        return vec[
            $this->timestampTz('created_at', $precision)->nullable(),
            $this->timestampTz('updated_at', $precision)->nullable(),
        ];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function nullableTimestampsTz(
        ?int $precision = null,
    ): vec<ColumnDefinition> {
        return $this->timestampsTz($precision);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function datetimes(?int $precision = null): vec<ColumnDefinition> {
        return vec[
            $this->dateTime('created_at', $precision)->nullable(),
            $this->dateTime('updated_at', $precision)->nullable(),
        ];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function softDeletes(
        string $column = 'deleted_at',
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timestamp($column, $precision)->nullable();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function softDeletesTz(
        string $column = 'deleted_at',
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->timestampTz($column, $precision)->nullable();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function softDeletesDatetime(
        string $column = 'deleted_at',
        ?int $precision = null,
    ): ColumnDefinition {
        return $this->dateTime($column, $precision)->nullable();
    }

    public function year(string $column): ColumnDefinition {
        return $this->addColumn('year', $column);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function binary(
        string $column,
        ?int $length = null,
        bool $fixed = false,
    ): ColumnDefinition {
        $definition = $this->addColumn('binary', $column);
        $definition->length = $length;
        $definition->fixed = $fixed;
        return $definition;
    }

    public function uuid(string $column = 'uuid'): ColumnDefinition {
        return $this->addColumn('uuid', $column);
    }

    public function foreignUuid(string $column): ForeignIdColumnDefinition {
        $definition = new ForeignIdColumnDefinition($this, 'uuid', $column);
        $this->addColumnDefinition($definition);
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function ulid(
        string $column = 'ulid',
        ?int $length = 26,
    ): ColumnDefinition {
        return $this->char($column, $length);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function foreignUlid(
        string $column,
        ?int $length = 26,
    ): ForeignIdColumnDefinition {
        $definition = new ForeignIdColumnDefinition($this, 'char', $column);
        $definition->length = $length ?? Builder::$defaultStringLength;
        $this->addColumnDefinition($definition);
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function ipAddress(string $column = 'ip_address'): ColumnDefinition {
        return $this->addColumn('ipAddress', $column);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function macAddress(
        string $column = 'mac_address',
    ): ColumnDefinition {
        return $this->addColumn('macAddress', $column);
    }

    public function geometry(
        string $column,
        ?string $subtype = null,
        int $srid = 0,
    ): ColumnDefinition {
        $definition = $this->addColumn('geometry', $column);
        $definition->subtype = $subtype;
        $definition->srid = $srid;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function geography(
        string $column,
        ?string $subtype = null,
        int $srid = 4326,
    ): ColumnDefinition {
        $definition = $this->addColumn('geography', $column);
        $definition->subtype = $subtype;
        $definition->srid = $srid;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function computed(
        string $column,
        \Illuminate\Contracts\Database\Query\Expression $expression,
    ): ColumnDefinition {
        $definition = $this->addColumn('computed', $column);
        $definition->expression = $expression;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function vector(
        string $column,
        ?int $dimensions = null,
    ): ColumnDefinition {
        $definition = $this->addColumn('vector', $column);
        if ($dimensions is nonnull && $dimensions !== 0)
            $definition->dimensions = $dimensions;
        return $definition;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tsvector(string $column): ColumnDefinition {
        return $this->addColumn('tsvector', $column);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function morphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        if (Builder::$defaultMorphKeyType === 'uuid') {
            $this->uuidMorphs($name, $indexName, $after);
        } else if (Builder::$defaultMorphKeyType === 'ulid') {
            $this->ulidMorphs($name, $indexName, $after);
        } else {
            $this->numericMorphs($name, $indexName, $after);
        }
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function nullableMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        if (Builder::$defaultMorphKeyType === 'uuid') {
            $this->nullableUuidMorphs($name, $indexName, $after);
        } else if (Builder::$defaultMorphKeyType === 'ulid') {
            $this->nullableUlidMorphs($name, $indexName, $after);
        } else {
            $this->nullableNumericMorphs($name, $indexName, $after);
        }
    }

    private function morphColumns(
        string $name,
        (function(string): ColumnDefinition) $id,
        bool $nullable,
        ?string $indexName,
        ?string $after,
    ): void {
        $type = $this->string($name.'_type');
        if ($nullable) $type->nullable();
        $type->after($after);
        $key = $id($name.'_id');
        if ($nullable) $key->nullable();
        $key->after($after is nonnull ? $name.'_type' : null);
        $this->index(vec[$name.'_type', $name.'_id'], $indexName);
    }

    public function numericMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->unsignedBigInteger($column),
            false,
            $indexName,
            $after,
        );
    }

    public function nullableNumericMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->unsignedBigInteger($column),
            true,
            $indexName,
            $after,
        );
    }

    public function uuidMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->uuid($column),
            false,
            $indexName,
            $after,
        );
    }

    public function nullableUuidMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->uuid($column),
            true,
            $indexName,
            $after,
        );
    }

    public function ulidMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->ulid($column),
            false,
            $indexName,
            $after,
        );
    }

    public function nullableUlidMorphs(
        string $name,
        ?string $indexName = null,
        ?string $after = null,
    ): void {
        $this->morphColumns(
            $name,
            $column ==> $this->ulid($column),
            true,
            $indexName,
            $after,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function rememberToken(): ColumnDefinition {
        return $this->string('remember_token', 100)->nullable();
    }

    public function rawColumn(
        string $column,
        \Illuminate\Contracts\Database\Query\Expression $definition,
    ): ColumnDefinition {
        $column = $this->addColumn('raw', $column);
        $column->definition = $definition;
        return $column;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function comment(string $comment): SchemaCommand {
        $command = $this->addCommand('tableComment');
        $command->comment = $comment;
        return $command;
    }

    protected function indexCommand(
        string $type,
        SchemaColumns $columns,
        ?string $index,
        ?string $algorithm = null,
        ?string $operatorClass = null,
    ): IndexDefinition {
        $columns = $columns is string ? vec[$columns] : $columns;
        $command = new IndexDefinition($type);
        $command->index = $index is null || $index === ''
            ? $this->createIndexName($type, $columns)
            : $index;
        $command->columns = Vec\map($columns, $column ==> $column);
        $command->algorithm = $algorithm;
        $command->operatorClass = $operatorClass;
        $this->commands[] = $command;
        return $command;
    }

    protected function dropIndexCommand(
        string $command,
        string $type,
        ?SchemaColumns $index,
    ): IndexDefinition {
        $columns = vec[];
        if ($index is vec<_>) {
            $columns = $index;
            $index = $this->createIndexName($type, $columns);
        }
        return $this->indexCommand($command, $columns, $index);
    }

    protected function createIndexName(
        string $type,
        vec<string> $columns,
    ): string {
        $table = $this->table;
        if ($this->grammar->prefixesIndexes()) {
            $dot = Str\search_last($this->table, '.');
            $table = $dot is null
                ? $this->prefix.$this->table
                : Str\slice($this->table, 0, $dot).
                '.'.
                $this->prefix.
                Str\slice($this->table, $dot + 1);
        }
        $index = Str\lowercase($table.'_'.Str\join($columns, '_').'_'.$type);
        return Str\replace_every($index, dict['-' => '_', '.' => '_']);
    }

    public function addColumn(string $type, string $name): ColumnDefinition {
        return $this->addColumnDefinition(new ColumnDefinition($type, $name));
    }

    protected function addColumnDefinition<T as ColumnDefinition>(
        T $definition,
    ): T {
        $this->columns[] = $definition;
        if (!$this->creating()) $this->commands[] = $definition;
        $after = $this->after;
        if ($after is nonnull) {
            $definition->after($after);
            $this->after = $definition->name;
        }
        return $definition;
    }

    // Adds the columns the callback defines after the given column (MySQL).
    public function after(
        string $column,
        (function(Blueprint): void) $callback,
    ): void {
        $this->after = $column;
        $callback($this);
        $this->after = null;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function removeColumn(string $name): this {
        $this->columns = Vec\filter($this->columns, $c ==> $c->name !== $name);
        $this->commands = Vec\filter(
            $this->commands,
            $c ==> !($c is ColumnDefinition) || $c->name !== $name,
        );
        return $this;
    }

    protected function addCommand(string $name): SchemaCommand {
        $command = $this->createCommand($name);
        $this->commands[] = $command;
        return $command;
    }

    protected function createCommand(string $name): SchemaCommand {
        return new SchemaCommand($name);
    }

    public function getTable(): string {
        return $this->table;
    }

    // Laravel's SQLite rebuild state. The SQLite grammar does not rebuild
    // tables yet, so no blueprint holds one and this is always null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getState(): ?BlueprintState {
        return null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPrefix(): string {
        return $this->prefix;
    }

    public function getGrammar(): Grammars\Grammar {
        return $this->grammar;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getColumns(): vec<ColumnDefinition> {
        return $this->columns;
    }

    public function getCommands(): vec<BlueprintCommand> {
        return $this->commands;
    }

    // The commands of the given name, in order.
    public function getCommandsNamed(string $name): vec<SchemaCommand> {
        return $this->commandsNamed(vec[$name]);
    }

    public function getAddedColumns(): vec<ColumnDefinition> {
        return Vec\filter($this->columns, $column ==> !$column->change);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getChangedColumns(): vec<ColumnDefinition> {
        return Vec\filter($this->columns, $column ==> $column->change);
    }

    protected function defaultTimePrecision(): ?int {
        return Builder::$defaultTimePrecision;
    }
}
