namespace Illuminate\Database\Schema\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\{ColumnDefault, SchemaCommand};
use type Illuminate\Contracts\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, ColumnDefinition};
use type Hacklar\Sql;

// The connection settings Laravel's schema grammars read: the table
// prefix, prefix_indexes, and MySQL's default charset, collation and
// engine. SQLite's use_native_json and use_native_jsonb choose json types.
type GrammarConfig = shape(
    ?'prefix' => string,
    ?'prefix_indexes' => bool,
    ?'charset' => string,
    ?'collation' => string,
    ?'engine' => string,
    ?'use_native_json' => bool,
    ?'use_native_jsonb' => bool,
);

/**
 * Laravel's schema grammar. Laravel compiles each command with a
 * compile<Name> method found by name; compileCommand() dispatches the
 * command names explicitly, and getType() and addModifiers() do the same
 * for column types and modifiers. Statements are \Hacklar\Sql values. A
 * grammar has no connection: Grammar::for() picks one per dialect, and the
 * settings Laravel reads from the connection come in a GrammarConfig.
 * Keywords such as foreign key actions, index algorithms and lock modes
 * are written from a fixed list, since raw SQL is built only from literals.
 */
abstract class Grammar extends \Illuminate\Database\Grammar {
    protected vec<string> $modifiers = vec[];
    protected bool $transactions = false;
    protected vec<string> $fluentCommands = vec[];

    public function __construct(protected GrammarConfig $config = shape()) {
        $this->tablePrefix = $config['prefix'] ?? '';
    }

    // The schema grammar for a dialect.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function for(
        \Hacklar\Dialect $dialect,
        GrammarConfig $config = shape(),
    ): Grammar {
        return $dialect === \Hacklar\Dialect::MYSQL
            ? new MySqlGrammar($config)
            : new SQLiteGrammar($config);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConfig(): GrammarConfig {
        return $this->config;
    }

    public function prefixesIndexes(): bool {
        return $this->config['prefix_indexes'] ?? false;
    }

    // The statements for one blueprint command; Laravel calls
    // compile<Name>() and skips commands with no compiler.
    public function compileCommand(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        switch ($command->name) {
            case 'create':
                return vec[$this->compileCreate($blueprint, $command)];
            case 'add':
                return vec[$this->compileAdd($blueprint, $command)];
            case 'change':
                return $this->compileChange($blueprint, $command);
            case 'drop':
                return vec[$this->compileDrop($blueprint, $command)];
            case 'dropIfExists':
                return vec[$this->compileDropIfExists($blueprint, $command)];
            case 'dropColumn':
                return $this->compileDropColumn($blueprint, $command);
            case 'renameColumn':
                return vec[$this->compileRenameColumn($blueprint, $command)];
            case 'rename':
                return vec[$this->compileRename($blueprint, $command)];
            case 'primary':
                return
                    self::optional($this->compilePrimary($blueprint, $command));
            case 'unique':
                return vec[$this->compileUnique($blueprint, $command)];
            case 'index':
                return vec[$this->compileIndex($blueprint, $command)];
            case 'fulltext':
                return vec[$this->compileFulltext($blueprint, $command)];
            case 'spatialIndex':
                return vec[$this->compileSpatialIndex($blueprint, $command)];
            case 'vectorIndex':
                return vec[$this->compileVectorIndex($blueprint, $command)];
            case 'foreign':
                return
                    self::optional($this->compileForeign($blueprint, $command));
            case 'dropPrimary':
                return self::optional(
                    $this->compileDropPrimary($blueprint, $command),
                );
            case 'dropUnique':
                return vec[$this->compileDropUnique($blueprint, $command)];
            case 'dropIndex':
                return vec[$this->compileDropIndex($blueprint, $command)];
            case 'dropFullText':
                return vec[$this->compileDropFullText($blueprint, $command)];
            case 'dropSpatialIndex':
                return
                    vec[$this->compileDropSpatialIndex($blueprint, $command)];
            case 'dropVectorIndex':
                return vec[$this->compileDropVectorIndex($blueprint, $command)];
            case 'dropForeign':
                return self::optional(
                    $this->compileDropForeign($blueprint, $command),
                );
            case 'renameIndex':
                return $this->compileRenameIndex($blueprint, $command);
            case 'tableComment':
                return self::optional(
                    $this->compileTableComment($blueprint, $command),
                );
            case 'AutoIncrementStartingValues':
                return self::optional(
                    $this->compileAutoIncrementStartingValues(
                        $blueprint,
                        $command,
                    ),
                );
            default:
                return vec[];
        }
    }

    private static function optional(?Sql $sql): vec<Sql> {
        return $sql is null ? vec[] : vec[$sql];
    }

    public function compileCreateDatabase(string $name): Sql {
        return Sql::raw('create database ')->then($this->wrapValue($name));
    }

    public function compileDropDatabaseIfExists(string $name): Sql {
        return
            Sql::raw('drop database if exists ')->then($this->wrapValue($name));
    }

    public function compileSchemas(): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving schemas.',
        );
    }

    public function compileTableExists(?string $schema, string $table): ?Sql {
        return null;
    }

    public function compileTables(?string $schema): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving tables.',
        );
    }

    public function compileViews(?string $schema): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving views.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileTypes(?string $schema): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving user-defined types.',
        );
    }

    public function compileColumns(?string $schema, string $table): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving columns.',
        );
    }

    public function compileIndexes(?string $schema, string $table): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving indexes.',
        );
    }

    public function compileForeignKeys(?string $schema, string $table): Sql {
        throw new \RuntimeException(
            'This database driver does not support retrieving foreign keys.',
        );
    }

    public function compileVectorIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'The database driver in use does not support vector indexes.',
        );
    }

    public function compileDropVectorIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'The database driver in use does not support vector indexes.',
        );
    }

    public function compileRenameColumn(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' rename column '))
            ->then($this->wrap($command->from ?? ''))
            ->then(Sql::raw(' to '))
            ->then($this->wrap($command->to ?? ''));
    }

    public function compileChange(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        throw new \RuntimeException(
            'This database driver does not support modifying columns.',
        );
    }

    public function compileFulltext(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'This database driver does not support fulltext index creation.',
        );
    }

    public function compileDropFullText(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'This database driver does not support fulltext index removal.',
        );
    }

    public function compileForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        invariant(
            $command is \Illuminate\Database\Schema\ForeignKeyDefinition,
            'Expected a foreign key command',
        );
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' add constraint '))
            ->then($this->wrap($command->index ?? ''))
            ->then(Sql::raw(' foreign key ('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(') references '))
            ->then($this->wrapTable($command->on ?? ''))
            ->then(Sql::raw(' ('))
            ->then($this->columnize(Vec\map($command->references, $c ==> $c)))
            ->then(Sql::raw(')'))
            ->then($this->foreignActions($command));
    }

    // The " on delete ..." and " on update ..." clauses.
    protected function foreignActions(
        \Illuminate\Database\Schema\ForeignKeyDefinition $command,
    ): Sql {
        $sql = Sql::raw('');
        $delete = $command->onDelete;
        if ($delete is nonnull)
            $sql = $sql->then(Sql::raw(' on delete '))
                ->then(self::foreignAction($delete));
        $update = $command->onUpdate;
        if ($update is nonnull)
            $sql = $sql->then(Sql::raw(' on update '))
                ->then(self::foreignAction($update));
        return $sql;
    }

    private static function foreignAction(string $action): Sql {
        switch (Str\lowercase($action)) {
            case 'cascade':
                return Sql::raw('cascade');
            case 'restrict':
                return Sql::raw('restrict');
            case 'set null':
                return Sql::raw('set null');
            case 'set default':
                return Sql::raw('set default');
            case 'no action':
                return Sql::raw('no action');
            default:
                throw new \InvalidArgumentException(
                    'Unsupported foreign key action: '.$action,
                );
        }
    }

    public function compileDropForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        throw new \RuntimeException(
            'This database driver does not support dropping foreign keys.',
        );
    }

    public function compileTableComment(
        Blueprint $_blueprint,
        SchemaCommand $_command,
    ): ?Sql {
        return null;
    }

    public function compileAutoIncrementStartingValues(
        Blueprint $_blueprint,
        SchemaCommand $_command,
    ): ?Sql {
        return null;
    }

    abstract public function compileCreate(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileAdd(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDrop(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDropIfExists(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDropColumn(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql>;

    abstract public function compileRename(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compilePrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql;

    abstract public function compileUnique(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDropPrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql;

    abstract public function compileDropUnique(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDropIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileDropSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql;

    abstract public function compileRenameIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql>;

    abstract public function compileEnableForeignKeyConstraints(): Sql;

    abstract public function compileDisableForeignKeyConstraints(): Sql;

    protected function getColumns(Blueprint $blueprint): vec<Sql> {
        return Vec\map(
            $blueprint->getAddedColumns(),
            $column ==> $this->getColumn($blueprint, $column),
        );
    }

    protected function getColumn(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): Sql {
        $sql = $this->wrap($column)
            ->then(Sql::raw(' '))
            ->then($this->getType($column));
        return $this->addModifiers($sql, $blueprint, $column);
    }

    // PHP method names ignore case, so Laravel's addColumn('datetime')
    // reaches typeDateTime(); these are the camel-cased type names.
    const dict<string, string> CAMEL_CASED_TYPES = dict[
        'tinytext' => 'tinyText',
        'mediumtext' => 'mediumText',
        'longtext' => 'longText',
        'tinyinteger' => 'tinyInteger',
        'smallinteger' => 'smallInteger',
        'mediuminteger' => 'mediumInteger',
        'biginteger' => 'bigInteger',
        'datetime' => 'dateTime',
        'datetimetz' => 'dateTimeTz',
        'timetz' => 'timeTz',
        'timestamptz' => 'timestampTz',
        'ipaddress' => 'ipAddress',
        'macaddress' => 'macAddress',
    ];

    // The column's SQL type; Laravel calls type<Type>().
    protected function getType(ColumnDefinition $column): Sql {
        $type = \HH\Lib\Str\lowercase($column->type);
        switch (static::CAMEL_CASED_TYPES[$type] ?? $type) {
            case 'char':
                return $this->typeChar($column);
            case 'string':
                return $this->typeString($column);
            case 'tinyText':
                return $this->typeTinyText($column);
            case 'text':
                return $this->typeText($column);
            case 'mediumText':
                return $this->typeMediumText($column);
            case 'longText':
                return $this->typeLongText($column);
            case 'integer':
                return $this->typeInteger($column);
            case 'tinyInteger':
                return $this->typeTinyInteger($column);
            case 'smallInteger':
                return $this->typeSmallInteger($column);
            case 'mediumInteger':
                return $this->typeMediumInteger($column);
            case 'bigInteger':
                return $this->typeBigInteger($column);
            case 'float':
                return $this->typeFloat($column);
            case 'double':
                return $this->typeDouble($column);
            case 'decimal':
                return $this->typeDecimal($column);
            case 'boolean':
                return $this->typeBoolean($column);
            case 'enum':
                return $this->typeEnum($column);
            case 'set':
                return $this->typeSet($column);
            case 'json':
                return $this->typeJson($column);
            case 'jsonb':
                return $this->typeJsonb($column);
            case 'date':
                return $this->typeDate($column);
            case 'dateTime':
                return $this->typeDateTime($column);
            case 'dateTimeTz':
                return $this->typeDateTimeTz($column);
            case 'time':
                return $this->typeTime($column);
            case 'timeTz':
                return $this->typeTimeTz($column);
            case 'timestamp':
                return $this->typeTimestamp($column);
            case 'timestampTz':
                return $this->typeTimestampTz($column);
            case 'year':
                return $this->typeYear($column);
            case 'binary':
                return $this->typeBinary($column);
            case 'uuid':
                return $this->typeUuid($column);
            case 'ipAddress':
                return $this->typeIpAddress($column);
            case 'macAddress':
                return $this->typeMacAddress($column);
            case 'geometry':
                return $this->typeGeometry($column);
            case 'geography':
                return $this->typeGeography($column);
            case 'computed':
                return $this->typeComputed($column);
            case 'vector':
                return $this->typeVector($column);
            case 'tsvector':
                return $this->typeTsvector($column);
            case 'raw':
                return $this->typeRaw($column);
            default:
                throw new \RuntimeException(
                    'Unsupported column type: '.$column->type,
                );
        }
    }

    abstract protected function typeChar(ColumnDefinition $column): Sql;
    abstract protected function typeString(ColumnDefinition $column): Sql;
    abstract protected function typeTinyText(ColumnDefinition $column): Sql;
    abstract protected function typeText(ColumnDefinition $column): Sql;
    abstract protected function typeMediumText(ColumnDefinition $column): Sql;
    abstract protected function typeLongText(ColumnDefinition $column): Sql;
    abstract protected function typeInteger(ColumnDefinition $column): Sql;
    abstract protected function typeTinyInteger(ColumnDefinition $column): Sql;
    abstract protected function typeSmallInteger(ColumnDefinition $column): Sql;
    abstract protected function typeMediumInteger(
        ColumnDefinition $column,
    ): Sql;
    abstract protected function typeBigInteger(ColumnDefinition $column): Sql;
    abstract protected function typeFloat(ColumnDefinition $column): Sql;
    abstract protected function typeDouble(ColumnDefinition $column): Sql;
    abstract protected function typeDecimal(ColumnDefinition $column): Sql;
    abstract protected function typeBoolean(ColumnDefinition $column): Sql;
    abstract protected function typeEnum(ColumnDefinition $column): Sql;
    abstract protected function typeJson(ColumnDefinition $column): Sql;
    abstract protected function typeJsonb(ColumnDefinition $column): Sql;
    abstract protected function typeDate(ColumnDefinition $column): Sql;
    abstract protected function typeDateTime(ColumnDefinition $column): Sql;
    abstract protected function typeDateTimeTz(ColumnDefinition $column): Sql;
    abstract protected function typeTime(ColumnDefinition $column): Sql;
    abstract protected function typeTimeTz(ColumnDefinition $column): Sql;
    abstract protected function typeTimestamp(ColumnDefinition $column): Sql;
    abstract protected function typeTimestampTz(ColumnDefinition $column): Sql;
    abstract protected function typeYear(ColumnDefinition $column): Sql;
    abstract protected function typeBinary(ColumnDefinition $column): Sql;
    abstract protected function typeUuid(ColumnDefinition $column): Sql;
    abstract protected function typeIpAddress(ColumnDefinition $column): Sql;
    abstract protected function typeMacAddress(ColumnDefinition $column): Sql;
    abstract protected function typeGeometry(ColumnDefinition $column): Sql;
    abstract protected function typeGeography(ColumnDefinition $column): Sql;

    protected function typeSet(ColumnDefinition $_column): Sql {
        throw new \RuntimeException(
            'This database driver does not support the set type.',
        );
    }

    protected function typeComputed(ColumnDefinition $column): Sql {
        throw new \RuntimeException(
            'This database driver does not support the computed type.',
        );
    }

    protected function typeVector(ColumnDefinition $column): Sql {
        throw new \RuntimeException(
            'This database driver does not support the vector type.',
        );
    }

    protected function typeTsvector(ColumnDefinition $column): Sql {
        throw new \RuntimeException(
            'This database driver does not support the tsvector type.',
        );
    }

    protected function typeRaw(ColumnDefinition $column): Sql {
        $definition = $column->definition;
        invariant($definition is nonnull, 'A raw column needs a definition');
        return $this->getValue($definition);
    }

    // Appends each of the grammar's modifiers in order; Laravel calls
    // modify<Modifier>().
    protected function addModifiers(
        Sql $sql,
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): Sql {
        foreach ($this->modifiers as $modifier) {
            $part = $this->modify($modifier, $blueprint, $column);
            if ($part is nonnull) $sql = $sql->then($part);
        }
        return $sql;
    }

    abstract protected function modify(
        string $modifier,
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql;

    protected function getCommandByName(
        Blueprint $blueprint,
        string $name,
    ): ?SchemaCommand {
        return C\first($this->getCommandsByName($blueprint, $name));
    }

    protected function getCommandsByName(
        Blueprint $blueprint,
        string $name,
    ): vec<SchemaCommand> {
        return $blueprint->getCommandsNamed($name);
    }

    protected function hasCommand(Blueprint $blueprint, string $name): bool {
        return !C\is_empty($blueprint->getCommandsNamed($name));
    }

    public function prefixArray(Sql $prefix, vec<Sql> $values): vec<Sql> {
        return Vec\map(
            $values,
            $value ==> $prefix->then(Sql::raw(' '))->then($value),
        );
    }

    // Laravel's schema grammar also takes a blueprint for its table, and
    // the base grammar's string or Expression.
    <<__Override>>
    public function wrapTable(mixed $table, ?string $prefix = null): Sql {
        if ($table is Blueprint)
            return parent::wrapTable($table->getTable(), $prefix);
        if ($table is string) return parent::wrapTable($table, $prefix);
        return parent::wrapTable($table as Expression, $prefix);
    }

    // Laravel's schema grammar also takes a column definition for its name.
    <<__Override>>
    public function wrap(mixed $value): Sql {
        if ($value is ColumnDefinition) return parent::wrap($value->name);
        if ($value is string) return parent::wrap($value);
        return parent::wrap($value as Expression);
    }

    // A default written into the column definition: expressions as is,
    // other values as quoted literals, booleans as '0' or '1'.
    protected function getDefaultValue(ColumnDefault $value): Sql {
        if ($value is Expression) return $this->getValue($value);
        if ($value is bool) return Sql::literal($value ? '1' : '0');
        return Sql::literal((string)$value);
    }

    // The " algorithm=..." and " lock=..." suffixes of MySQL DDL.
    protected static function lockMode(string $lock): Sql {
        switch (Str\lowercase($lock)) {
            case 'none':
                return Sql::raw(', lock=none');
            case 'shared':
                return Sql::raw(', lock=shared');
            case 'default':
                return Sql::raw(', lock=default');
            case 'exclusive':
                return Sql::raw(', lock=exclusive');
            default:
                throw new \InvalidArgumentException('Unsupported lock: '.$lock);
        }
    }

    protected static function indexAlgorithm(string $algorithm): Sql {
        switch (Str\lowercase($algorithm)) {
            case 'btree':
                return Sql::raw('btree');
            case 'hash':
                return Sql::raw('hash');
            case 'rtree':
                return Sql::raw('rtree');
            default:
                throw new \InvalidArgumentException(
                    'Unsupported index algorithm: '.$algorithm,
                );
        }
    }

    public function getFluentCommands(): vec<string> {
        return $this->fluentCommands;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function supportsSchemaTransactions(): bool {
        return $this->transactions;
    }
}
