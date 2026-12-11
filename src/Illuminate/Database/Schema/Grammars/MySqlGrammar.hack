namespace Illuminate\Database\Schema\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\SchemaCommand;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, ColumnDefinition};
use type Hacklar\Sql;

/**
 * Laravel's MySQL schema grammar, for MySQL 8.0.13 and later: renameColumn
 * uses RENAME COLUMN (Laravel's legacy CHANGE form reads the live column),
 * and date and year defaults of useCurrent() are expressions. Identifiers
 * are quoted by the native query builder rather than written with
 * backticks. Charset and engine names are quoted as identifiers and
 * collations as strings, which MySQL accepts for both.
 */
<<__Sealed(MariaDbGrammar::class)>>
class MySqlGrammar extends Grammar {
    protected vec<string> $modifiers = vec[
        'Unsigned',
        'Charset',
        'Collate',
        'VirtualAs',
        'StoredAs',
        'Nullable',
        'Default',
        'OnUpdate',
        'Invisible',
        'Increment',
        'Comment',
        'After',
        'First',
    ];
    protected vec<string> $serials = vec[
        'bigInteger',
        'integer',
        'mediumInteger',
        'smallInteger',
        'tinyInteger',
    ];
    protected vec<string> $fluentCommands = vec['AutoIncrementStartingValues'];

    <<__Override>>
    public function compileCreateDatabase(string $name): Sql {
        $sql = parent::compileCreateDatabase($name);
        $charset = $this->config['charset'] ?? null;
        if ($charset is nonnull)
            $sql = $sql->then(Sql::raw(' default character set '))
                ->then($this->wrapValue($charset));
        $collation = $this->config['collation'] ?? null;
        if ($collation is nonnull)
            $sql = $sql->then(Sql::raw(' default collate '))
                ->then($this->wrapValue($collation));
        return $sql;
    }

    <<__Override>>
    public function compileSchemas(): Sql {
        return
            Sql::raw('select schema_name as name, schema_name = schema() as ')
                ->then(Sql::identifier('default'))
                ->then(Sql::raw(' from information_schema.schemata where '))
                ->then($this->compileSchemaWhereClause(null, 'schema_name'))
                ->then(Sql::raw(' order by schema_name'));
    }

    private function schemaOrCurrent(?string $schema): Sql {
        return $schema is null || $schema === ''
            ? Sql::raw('schema()')
            : $this->quoteString($schema);
    }

    <<__Override>>
    public function compileTableExists(?string $schema, string $table): ?Sql {
        return Sql::raw(
            'select exists (select 1 from information_schema.tables where table_schema = ',
        )
            ->then($this->schemaOrCurrent($schema))
            ->then(Sql::raw(' and table_name = '))
            ->then($this->quoteString($table))
            ->then(Sql::raw(' and table_type in ('))
            ->then($this->quoteString(vec['BASE TABLE', 'SYSTEM VERSIONED']))
            ->then(Sql::raw(')) as '))
            ->then(Sql::identifier('exists'));
    }

    <<__Override>>
    public function compileTables(?string $schema): Sql {
        return Sql::raw('select table_name as name, table_schema as ')
            ->then(Sql::identifier('schema'))
            ->then(Sql::raw(
                ', (data_length + index_length) as size, table_comment as comment, engine as engine, table_collation as collation from information_schema.tables where table_type in (',
            ))
            ->then($this->quoteString(vec['BASE TABLE', 'SYSTEM VERSIONED']))
            ->then(Sql::raw(') and '))
            ->then($this->compileSchemaWhereClause($schema, 'table_schema'))
            ->then(Sql::raw(' order by table_schema, table_name'));
    }

    <<__Override>>
    public function compileViews(?string $schema): Sql {
        return Sql::raw('select table_name as name, table_schema as ')
            ->then(Sql::identifier('schema'))
            ->then(Sql::raw(
                ', view_definition as definition from information_schema.views where ',
            ))
            ->then($this->compileSchemaWhereClause($schema, 'table_schema'))
            ->then(Sql::raw(' order by table_schema, table_name'));
    }

    protected function compileSchemaWhereClause(
        ?string $schema,
        string $column,
    ): Sql {
        $sql = Sql::identifier($column);
        if ($schema is nonnull && $schema !== '')
            return
                $sql->then(Sql::raw(' = '))->then($this->quoteString($schema));
        return $sql->then(Sql::raw(' not in ('))
            ->then(
                $this->quoteString(
                    vec[
                        'information_schema',
                        'mysql',
                        'ndbinfo',
                        'performance_schema',
                        'sys',
                    ],
                ),
            )
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileColumns(?string $schema, string $table): Sql {
        return Sql::raw(
            'select column_name as name, data_type as type_name, column_type as type, collation_name as collation, is_nullable as nullable, column_default as ',
        )
            ->then(Sql::identifier('default'))
            ->then(Sql::raw(
                ', column_comment as comment, generation_expression as expression, extra as extra from information_schema.columns where table_schema = ',
            ))
            ->then($this->schemaOrCurrent($schema))
            ->then(Sql::raw(' and table_name = '))
            ->then($this->quoteString($table))
            ->then(Sql::raw(' order by ordinal_position asc'));
    }

    <<__Override>>
    public function compileIndexes(?string $schema, string $table): Sql {
        return Sql::raw(
            'select index_name as name, group_concat(column_name order by seq_in_index) as columns, index_type as type, not non_unique as ',
        )
            ->then(Sql::identifier('unique'))
            ->then(Sql::raw(
                ' from information_schema.statistics where table_schema = ',
            ))
            ->then($this->schemaOrCurrent($schema))
            ->then(Sql::raw(' and table_name = '))
            ->then($this->quoteString($table))
            ->then(Sql::raw(' group by index_name, index_type, non_unique'));
    }

    <<__Override>>
    public function compileForeignKeys(?string $schema, string $table): Sql {
        $schema = $this->schemaOrCurrent($schema);
        $table = $this->quoteString($table);
        return Sql::raw(
            'select kc.constraint_name as name, group_concat(kc.column_name order by kc.ordinal_position) as columns, kc.referenced_table_schema as foreign_schema, kc.referenced_table_name as foreign_table, group_concat(kc.referenced_column_name order by kc.ordinal_position) as foreign_columns, rc.update_rule as on_update, rc.delete_rule as on_delete from information_schema.key_column_usage kc join information_schema.referential_constraints rc on kc.constraint_schema = rc.constraint_schema and kc.constraint_name = rc.constraint_name where kc.table_schema = ',
        )
            ->then($schema)
            ->then(Sql::raw(' and kc.table_name = '))
            ->then($table)
            ->then(Sql::raw(
                ' and kc.referenced_table_name is not null and rc.constraint_schema = ',
            ))
            ->then($schema)
            ->then(Sql::raw(' and rc.table_name = '))
            ->then($table)
            ->then(Sql::raw(
                ' group by kc.constraint_name, kc.referenced_table_schema, kc.referenced_table_name, rc.update_rule, rc.delete_rule',
            ));
    }

    <<__Override>>
    public function compileCreate(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        $sql = $this->compileCreateTable($blueprint, $command);
        $sql = $this->compileCreateEncoding($sql, $blueprint);
        return $this->compileCreateEngine($sql, $blueprint);
    }

    protected function compileCreateTable(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        $structure = $this->getColumns($blueprint);
        $primary = $this->getCommandByName($blueprint, 'primary');
        if ($primary is nonnull) {
            $algorithm = $primary->algorithm;
            $structure[] = Sql::raw('primary key ')
                ->then(
                    $algorithm is null
                        ? Sql::raw('')
                        : Sql::raw('using ')
                            ->then(self::indexAlgorithm($algorithm)),
                )
                ->then(Sql::raw('('))
                ->then($this->columnize($primary->columns))
                ->then(Sql::raw(')'));
            $primary->shouldBeSkipped = true;
        }
        return (
            $blueprint->temporary
                ? Sql::raw('create temporary table ')
                : Sql::raw('create table ')
        )
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' ('))
            ->then(Sql::join($structure, Sql::raw(', ')))
            ->then(Sql::raw(')'));
    }

    protected function compileCreateEncoding(
        Sql $sql,
        Blueprint $blueprint,
    ): Sql {
        $charset = $blueprint->charset ?? ($this->config['charset'] ?? null);
        if ($charset is nonnull)
            $sql = $sql->then(Sql::raw(' default character set '))
                ->then($this->wrapValue($charset));
        $collation =
            $blueprint->collation ?? ($this->config['collation'] ?? null);
        if ($collation is nonnull)
            $sql = $sql->then(Sql::raw(' collate '))
                ->then(Sql::literal($collation));
        return $sql;
    }

    protected function compileCreateEngine(
        Sql $sql,
        Blueprint $blueprint,
    ): Sql {
        $engine = $blueprint->engine ?? ($this->config['engine'] ?? null);
        return $engine is null
            ? $sql
            : $sql->then(Sql::raw(' engine = '))
                ->then($this->wrapValue($engine));
    }

    private static function columnSuffixes(ColumnDefinition $column): Sql {
        $sql =
            $column->instant ? Sql::raw(', algorithm=instant') : Sql::raw('');
        $lock = $column->lock;
        return $lock is null ? $sql : $sql->then(self::lockMode($lock));
    }

    private static function commandSuffixes(SchemaCommand $command): Sql {
        $sql = $command->inplace
            ? Sql::raw(', algorithm=inplace')
            : (
                $command->instant
                    ? Sql::raw(', algorithm=instant')
                    : Sql::raw('')
            );
        $lock = $command->lock;
        return $lock is null ? $sql : $sql->then(self::lockMode($lock));
    }

    <<__Override>>
    public function compileAdd(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        $column = $command->column;
        invariant($column is nonnull, 'An add command needs a column');
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' add '))
            ->then($this->getColumn($blueprint, $column))
            ->then(self::columnSuffixes($column));
    }

    <<__Override>>
    public function compileAutoIncrementStartingValues(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        $column = $command->column;
        $value = $column?->startingValue;
        if ($column is null || !$column->autoIncrement || $value is null)
            return null;
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' auto_increment = '))
            ->then(Sql::integer($value));
    }

    <<__Override>>
    public function compileChange(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        $column = $command->column;
        invariant($column is nonnull, 'A change command needs a column');
        $renameTo = $column->renameTo;
        $sql = Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(
                $renameTo is null ? Sql::raw(' modify ') : Sql::raw(' change '),
            )
            ->then($this->wrap($column))
            ->then(
                $renameTo is null
                    ? Sql::raw('')
                    : Sql::raw(' ')->then($this->wrap($renameTo)),
            )
            ->then(Sql::raw(' '))
            ->then($this->getType($column));
        $sql = $this->addModifiers($sql, $blueprint, $column);
        return vec[$sql->then(self::columnSuffixes($column))];
    }

    <<__Override>>
    public function compilePrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        $algorithm = $command->algorithm;
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' add primary key '))
            ->then(
                $algorithm is null
                    ? Sql::raw('')
                    : Sql::raw('using ')->then(
                        self::indexAlgorithm($algorithm),
                    ),
            )
            ->then(Sql::raw('('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(')'))
            ->then(self::commandSuffixes($command));
    }

    <<__Override>>
    public function compileUnique(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileKey($blueprint, $command, Sql::raw('unique'));
    }

    <<__Override>>
    public function compileIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileKey($blueprint, $command, Sql::raw('index'));
    }

    <<__Override>>
    public function compileFulltext(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileKey($blueprint, $command, Sql::raw('fulltext'));
    }

    <<__Override>>
    public function compileSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return
            $this->compileKey($blueprint, $command, Sql::raw('spatial index'));
    }

    protected function compileKey(
        Blueprint $blueprint,
        SchemaCommand $command,
        Sql $type,
    ): Sql {
        $algorithm = $command->algorithm;
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' add '))
            ->then($type)
            ->then(Sql::raw(' '))
            ->then($this->wrap($command->index ?? ''))
            ->then(
                $algorithm is null
                    ? Sql::raw('')
                    : Sql::raw(' using ')->then(
                        self::indexAlgorithm($algorithm),
                    ),
            )
            ->then(Sql::raw('('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(')'))
            ->then(self::commandSuffixes($command));
    }

    <<__Override>>
    public function compileDrop(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('drop table ')->then($this->wrapTable($blueprint));
    }

    <<__Override>>
    public function compileDropIfExists(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('drop table if exists ')->then(
            $this->wrapTable($blueprint),
        );
    }

    <<__Override>>
    public function compileDropColumn(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        $columns = $this->prefixArray(
            Sql::raw('drop'),
            $this->wrapArray($command->columns),
        );
        return vec[
            Sql::raw('alter table ')
                ->then($this->wrapTable($blueprint))
                ->then(Sql::raw(' '))
                ->then(Sql::join($columns, Sql::raw(', ')))
                ->then(self::commandSuffixes($command)),
        ];
    }

    <<__Override>>
    public function compileDropPrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' drop primary key'));
    }

    <<__Override>>
    public function compileDropUnique(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileDropIndex($blueprint, $command);
    }

    <<__Override>>
    public function compileDropIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' drop index '))
            ->then($this->wrap($command->index ?? ''));
    }

    <<__Override>>
    public function compileDropFullText(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileDropIndex($blueprint, $command);
    }

    <<__Override>>
    public function compileDropSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileDropIndex($blueprint, $command);
    }

    <<__Override>>
    public function compileForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        $sql = parent::compileForeign($blueprint, $command);
        return $sql?->then(self::commandSuffixes($command));
    }

    <<__Override>>
    public function compileDropForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' drop foreign key '))
            ->then($this->wrap($command->index ?? ''));
    }

    <<__Override>>
    public function compileRename(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('rename table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' to '))
            ->then($this->wrapTable($command->to ?? ''));
    }

    <<__Override>>
    public function compileRenameIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        return vec[
            Sql::raw('alter table ')
                ->then($this->wrapTable($blueprint))
                ->then(Sql::raw(' rename index '))
                ->then($this->wrap($command->from ?? ''))
                ->then(Sql::raw(' to '))
                ->then($this->wrap($command->to ?? '')),
        ];
    }

    public function compileDropAllTables(vec<string> $tables): Sql {
        return Sql::raw('drop table ')
            ->then(Sql::join($this->escapeNames($tables), Sql::raw(', ')));
    }

    public function compileDropAllViews(vec<string> $views): Sql {
        return Sql::raw('drop view ')
            ->then(Sql::join($this->escapeNames($views), Sql::raw(', ')));
    }

    // Without Laravel's trailing semicolon: AsyncMysql refuses statements
    // that contain one.
    <<__Override>>
    public function compileEnableForeignKeyConstraints(): Sql {
        return Sql::raw('SET FOREIGN_KEY_CHECKS=1');
    }

    <<__Override>>
    public function compileDisableForeignKeyConstraints(): Sql {
        return Sql::raw('SET FOREIGN_KEY_CHECKS=0');
    }

    <<__Override>>
    public function compileTableComment(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' comment = '))
            ->then(Sql::literal($command->comment ?? ''));
    }

    // Each possibly schema-qualified name, quoted segment by segment.
    public function escapeNames(vec<string> $names): vec<Sql> {
        return Vec\map(
            $names,
            $name ==> Sql::join(
                Vec\map(
                    Str\split($name, '.'),
                    $part ==> $this->wrapValue($part),
                ),
                Sql::raw('.'),
            ),
        );
    }

    <<__Override>>
    protected function typeChar(ColumnDefinition $column): Sql {
        return Sql::raw('char(')->then(Sql::integer($column->length ?? 255))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeString(ColumnDefinition $column): Sql {
        return Sql::raw('varchar(')->then(Sql::integer($column->length ?? 255))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeTinyText(ColumnDefinition $column): Sql {
        return Sql::raw('tinytext');
    }

    <<__Override>>
    protected function typeText(ColumnDefinition $column): Sql {
        return Sql::raw('text');
    }

    <<__Override>>
    protected function typeMediumText(ColumnDefinition $column): Sql {
        return Sql::raw('mediumtext');
    }

    <<__Override>>
    protected function typeLongText(ColumnDefinition $column): Sql {
        return Sql::raw('longtext');
    }

    <<__Override>>
    protected function typeBigInteger(ColumnDefinition $column): Sql {
        return Sql::raw('bigint');
    }

    <<__Override>>
    protected function typeInteger(ColumnDefinition $column): Sql {
        return Sql::raw('int');
    }

    <<__Override>>
    protected function typeMediumInteger(ColumnDefinition $column): Sql {
        return Sql::raw('mediumint');
    }

    <<__Override>>
    protected function typeTinyInteger(ColumnDefinition $column): Sql {
        return Sql::raw('tinyint');
    }

    <<__Override>>
    protected function typeSmallInteger(ColumnDefinition $column): Sql {
        return Sql::raw('smallint');
    }

    <<__Override>>
    protected function typeFloat(ColumnDefinition $column): Sql {
        $precision = $column->precision;
        return $precision is null || $precision === 0
            ? Sql::raw('float')
            : Sql::raw('float(')->then(Sql::integer($precision))
                ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeDouble(ColumnDefinition $column): Sql {
        return Sql::raw('double');
    }

    <<__Override>>
    protected function typeDecimal(ColumnDefinition $column): Sql {
        return Sql::raw('decimal(')
            ->then(Sql::integer($column->total ?? 8))
            ->then(Sql::raw(', '))
            ->then(Sql::integer($column->places ?? 2))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeBoolean(ColumnDefinition $column): Sql {
        return Sql::raw('tinyint(1)');
    }

    <<__Override>>
    protected function typeEnum(ColumnDefinition $column): Sql {
        return Sql::raw('enum(')->then($this->quoteString($column->allowed))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeSet(ColumnDefinition $column): Sql {
        return Sql::raw('set(')->then($this->quoteString($column->allowed))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeJson(ColumnDefinition $column): Sql {
        return Sql::raw('json');
    }

    <<__Override>>
    protected function typeJsonb(ColumnDefinition $column): Sql {
        return Sql::raw('json');
    }

    <<__Override>>
    protected function typeDate(ColumnDefinition $column): Sql {
        if ($column->useCurrent)
            $column->default(new Expression(Sql::raw('(CURDATE())')));
        return Sql::raw('date');
    }

    // CURRENT_TIMESTAMP with the column's fractional seconds precision.
    private static function currentTimestamp(?int $precision): Sql {
        return $precision is null || $precision === 0
            ? Sql::raw('CURRENT_TIMESTAMP')
            : Sql::raw('CURRENT_TIMESTAMP(')->then(Sql::integer($precision))
                ->then(Sql::raw(')'));
    }

    private static function withPrecision(Sql $type, ?int $precision): Sql {
        return $precision is null || $precision === 0
            ? $type
            : $type->then(Sql::raw('('))
                ->then(Sql::integer($precision))
                ->then(Sql::raw(')'));
    }

    private function applyCurrent(ColumnDefinition $column): void {
        $current = self::currentTimestamp($column->precision);
        if ($column->useCurrent) $column->default(new Expression($current));
        if ($column->useCurrentOnUpdate)
            $column->onUpdate(new Expression($current));
    }

    <<__Override>>
    protected function typeDateTime(ColumnDefinition $column): Sql {
        $this->applyCurrent($column);
        return self::withPrecision(Sql::raw('datetime'), $column->precision);
    }

    <<__Override>>
    protected function typeDateTimeTz(ColumnDefinition $column): Sql {
        return $this->typeDateTime($column);
    }

    <<__Override>>
    protected function typeTime(ColumnDefinition $column): Sql {
        return self::withPrecision(Sql::raw('time'), $column->precision);
    }

    <<__Override>>
    protected function typeTimeTz(ColumnDefinition $column): Sql {
        return $this->typeTime($column);
    }

    <<__Override>>
    protected function typeTimestamp(ColumnDefinition $column): Sql {
        $this->applyCurrent($column);
        return self::withPrecision(Sql::raw('timestamp'), $column->precision);
    }

    <<__Override>>
    protected function typeTimestampTz(ColumnDefinition $column): Sql {
        return $this->typeTimestamp($column);
    }

    <<__Override>>
    protected function typeYear(ColumnDefinition $column): Sql {
        if ($column->useCurrent)
            $column->default(new Expression(Sql::raw('(YEAR(CURDATE()))')));
        return Sql::raw('year');
    }

    <<__Override>>
    protected function typeBinary(ColumnDefinition $column): Sql {
        $length = $column->length;
        if ($length is null || $length === 0) return Sql::raw('blob');
        return ($column->fixed ? Sql::raw('binary(') : Sql::raw('varbinary('))
            ->then(Sql::integer($length))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    protected function typeUuid(ColumnDefinition $column): Sql {
        return Sql::raw('char(36)');
    }

    <<__Override>>
    protected function typeIpAddress(ColumnDefinition $column): Sql {
        return Sql::raw('varchar(45)');
    }

    <<__Override>>
    protected function typeMacAddress(ColumnDefinition $column): Sql {
        return Sql::raw('varchar(17)');
    }

    protected static function geometrySubtype(?string $subtype): Sql {
        switch ($subtype is null ? '' : Str\lowercase($subtype)) {
            case 'point':
                return Sql::raw('point');
            case 'linestring':
                return Sql::raw('linestring');
            case 'polygon':
                return Sql::raw('polygon');
            case 'geometrycollection':
                return Sql::raw('geometrycollection');
            case 'multipoint':
                return Sql::raw('multipoint');
            case 'multilinestring':
                return Sql::raw('multilinestring');
            case 'multipolygon':
                return Sql::raw('multipolygon');
            default:
                return Sql::raw('geometry');
        }
    }

    <<__Override>>
    protected function typeGeometry(ColumnDefinition $column): Sql {
        $sql = self::geometrySubtype($column->subtype);
        $srid = $column->srid;
        return $srid is null || $srid === 0
            ? $sql
            : $sql->then(Sql::raw(' srid '))->then(Sql::integer($srid));
    }

    <<__Override>>
    protected function typeGeography(ColumnDefinition $column): Sql {
        return $this->typeGeometry($column);
    }

    <<__Override>>
    protected function typeComputed(ColumnDefinition $column): Sql {
        throw new \RuntimeException(
            'This database driver requires a type, see the virtualAs / storedAs modifiers.',
        );
    }

    <<__Override>>
    protected function typeVector(ColumnDefinition $column): Sql {
        $dimensions = $column->dimensions;
        return $dimensions is null
            ? Sql::raw('vector')
            : Sql::raw('vector(')->then(Sql::integer($dimensions))
                ->then(Sql::raw(')'));
    }

    // Laravel calls the modify{Name} method for each modifier it lists.
    <<__Override>>
    protected function modify(
        string $modifier,
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        switch ($modifier) {
            case 'VirtualAs':
                return $this->modifyVirtualAs($blueprint, $column);
            case 'StoredAs':
                return $this->modifyStoredAs($blueprint, $column);
            case 'Unsigned':
                return $this->modifyUnsigned($blueprint, $column);
            case 'Charset':
                return $this->modifyCharset($blueprint, $column);
            case 'Collate':
                return $this->modifyCollate($blueprint, $column);
            case 'Nullable':
                return $this->modifyNullable($blueprint, $column);
            case 'Invisible':
                return $this->modifyInvisible($blueprint, $column);
            case 'Default':
                return $this->modifyDefault($blueprint, $column);
            case 'OnUpdate':
                return $this->modifyOnUpdate($blueprint, $column);
            case 'Increment':
                return $this->modifyIncrement($blueprint, $column);
            case 'First':
                return $this->modifyFirst($blueprint, $column);
            case 'After':
                return $this->modifyAfter($blueprint, $column);
            case 'Comment':
                return $this->modifyComment($blueprint, $column);
            default:
                return null;
        }
    }

    protected function modifyVirtualAs(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $virtualAs = $column->virtualAs;
        return $virtualAs is null
            ? null
            : Sql::raw(' as (')->then($this->getValue($virtualAs))
                ->then(Sql::raw(')'));
    }

    protected function modifyStoredAs(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $storedAs = $column->storedAs;
        return $storedAs is null
            ? null
            : Sql::raw(' as (')->then($this->getValue($storedAs))
                ->then(Sql::raw(') stored'));
    }

    protected function modifyUnsigned(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        return $column->unsigned ? Sql::raw(' unsigned') : null;
    }

    protected function modifyCharset(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $charset = $column->charset;
        return $charset is null
            ? null
            : Sql::raw(' character set ')->then($this->wrapValue($charset));
    }

    protected function modifyCollate(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $collation = $column->collation;
        return $collation is null
            ? null
            : Sql::raw(' collate ')->then(Sql::literal($collation));
    }

    protected function modifyNullable(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        if ($column->virtualAs is null && $column->storedAs is null)
            return $column->nullable === true
                ? Sql::raw(' null')
                : Sql::raw(' not null');
        return $column->nullable === false ? Sql::raw(' not null') : null;
    }

    protected function modifyInvisible(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        return $column->invisible ? Sql::raw(' invisible') : null;
    }

    protected function modifyDefault(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $default = $column->default;
        return $default is null
            ? null
            : Sql::raw(' default ')->then($this->getDefaultValue($default));
    }

    protected function modifyOnUpdate(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $onUpdate = $column->onUpdate;
        return $onUpdate is null
            ? null
            : Sql::raw(' on update ')->then($this->getValue($onUpdate));
    }

    protected function modifyIncrement(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        if (
            !C\contains($this->serials, $column->type) ||
            !$column->autoIncrement
        ) return null;
        return $this->hasCommand($blueprint, 'primary') ||
            ($column->change && $column->primary is null)
            ? Sql::raw(' auto_increment')
            : Sql::raw(' auto_increment primary key');
    }

    protected function modifyFirst(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        return $column->first ? Sql::raw(' first') : null;
    }

    protected function modifyAfter(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $after = $column->after;
        return $after is null
            ? null
            : Sql::raw(' after ')->then($this->wrap($after));
    }

    protected function modifyComment(
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $comment = $column->comment;
        return $comment is null
            ? null
            : Sql::raw(' comment ')->then(Sql::literal($comment));
    }
}
