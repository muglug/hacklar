namespace Illuminate\Database\Schema\Grammars;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\SchemaCommand;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{
    Blueprint,
    ColumnDefinition,
    ForeignKeyDefinition,
};
use type Hacklar\Sql;

/**
 * Laravel's SQLite schema grammar, for SQLite 3.35 and later (native DROP
 * COLUMN). Altering a column, or adding or dropping a primary or foreign
 * key on an existing table, needs Laravel's table rebuild, which reads the
 * live table; the blueprint rejects those commands. renameIndex also reads
 * the live index and is not supported. Pragma names come from a fixed list.
 */
final class SQLiteGrammar extends Grammar {
    protected vec<string> $modifiers = vec[
        'Increment',
        'Nullable',
        'Default',
        'Collate',
        'VirtualAs',
        'StoredAs',
    ];
    protected vec<string> $serials = vec[
        'bigInteger',
        'integer',
        'mediumInteger',
        'smallInteger',
        'tinyInteger',
    ];

    public function getAlterCommands(): vec<string> {
        return
            vec['change', 'primary', 'dropPrimary', 'foreign', 'dropForeign'];
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function compileSqlCreateStatement(
        ?string $schema,
        string $name,
        string $type = 'table',
    ): Sql {
        return Sql::raw('select "sql" from ')
            ->then($this->wrapValue($schema ?? 'main'))
            ->then(Sql::raw('.sqlite_master where type = '))
            ->then($this->quoteString($type))
            ->then(Sql::raw(' and name = '))
            ->then($this->quoteString($name));
    }

    public function compileDbstatExists(): Sql {
        return Sql::raw(
            "select exists (select 1 from pragma_compile_options where compile_options = 'ENABLE_DBSTAT_VTAB') as enabled",
        );
    }

    <<__Override>>
    public function compileSchemas(): Sql {
        return Sql::raw(
            'select name, file as path, name = \'main\' as "default" from pragma_database_list order by name',
        );
    }

    <<__Override>>
    public function compileTableExists(?string $schema, string $table): ?Sql {
        return Sql::raw('select exists (select 1 from ')
            ->then($this->wrapValue($schema ?? 'main'))
            ->then(Sql::raw('.sqlite_master where name = '))
            ->then($this->quoteString($table))
            ->then(Sql::raw(' and type = \'table\') as "exists"'));
    }

    <<__Override>>
    public function compileTables(
        ?string $schema,
        bool $withSize = false,
    ): Sql {
        $sql = Sql::raw('select tl.name as name, tl.schema as schema');
        if ($withSize)
            $sql = $sql->then(Sql::raw(
                ', (select sum(s.pgsize) from (select tl.name as name union select il.name as name from pragma_index_list(tl.name, tl.schema) as il) as es join dbstat(tl.schema) as s on s.name = es.name) as size',
            ));
        $sql = $sql->then(Sql::raw(' from pragma_table_list as tl where'));
        if ($schema is nonnull && $schema !== '')
            $sql = $sql->then(Sql::raw(' tl.schema = '))
                ->then($this->quoteString($schema))
                ->then(Sql::raw(' and'));
        return $sql->then(Sql::raw(
            " tl.type in ('table', 'virtual') and tl.name not like 'sqlite\\_%%' escape '\\' order by tl.schema, tl.name",
        ));
    }

    // The tables of one schema on SQLite before 3.37, which has no
    // pragma_table_list: read from the schema's sqlite_master, with sizes
    // from dbstat when it is available.
    public function compileLegacyTables(
        string $schema,
        bool $withSize = false,
    ): Sql {
        if ($withSize)
            return Sql::raw('select m.tbl_name as name, ')
                ->then($this->quoteString($schema))
                ->then(Sql::raw(' as schema, sum(s.pgsize) as size from '))
                ->then($this->wrapValue($schema))
                ->then(Sql::raw('.sqlite_master as m join dbstat('))
                ->then($this->quoteString($schema))
                ->then(Sql::raw(
                    ") as s on s.name = m.name where m.type in ('table', 'index') and m.tbl_name not like 'sqlite\\_%%' escape '\\' group by m.tbl_name order by m.tbl_name",
                ));
        return Sql::raw('select name, ')
            ->then($this->quoteString($schema))
            ->then(Sql::raw(' as schema from '))
            ->then($this->wrapValue($schema))
            ->then(Sql::raw(
                ".sqlite_master where type = 'table' and name not like 'sqlite\\_%%' escape '\\' order by name",
            ));
    }

    <<__Override>>
    public function compileViews(?string $schema): Sql {
        $schema ??= 'main';
        return Sql::raw('select name, ')
            ->then($this->quoteString($schema))
            ->then(Sql::raw(' as schema, sql as definition from '))
            ->then($this->wrapValue($schema))
            ->then(
                Sql::raw(".sqlite_master where type = 'view' order by name"),
            );
    }

    <<__Override>>
    public function compileColumns(?string $schema, string $table): Sql {
        return Sql::raw(
            'select name, type, not "notnull" as "nullable", dflt_value as "default", pk as "primary", hidden as "extra" from pragma_table_xinfo(',
        )
            ->then($this->quoteString($table))
            ->then(Sql::raw(', '))
            ->then($this->quoteString($schema ?? 'main'))
            ->then(Sql::raw(') order by cid asc'));
    }

    <<__Override>>
    public function compileIndexes(?string $schema, string $table): Sql {
        $table = $this->quoteString($table);
        $schema = $this->quoteString($schema ?? 'main');
        return Sql::raw(
            'select \'primary\' as name, group_concat(col) as columns, 1 as "unique", 1 as "primary" from (select name as col from pragma_table_xinfo(',
        )
            ->then($table)
            ->then(Sql::raw(', '))
            ->then($schema)
            ->then(Sql::raw(
                ') where pk > 0 order by pk, cid) group by name union select name, group_concat(col) as columns, "unique", origin = \'pk\' as "primary" from (select il.*, ii.name as col from pragma_index_list(',
            ))
            ->then($table)
            ->then(Sql::raw(', '))
            ->then($schema)
            ->then(Sql::raw(') il, pragma_index_info(il.name, '))
            ->then($schema)
            ->then(Sql::raw(
                ') ii order by il.seq, ii.seqno) group by name, "unique", "primary"',
            ));
    }

    <<__Override>>
    public function compileForeignKeys(?string $schema, string $table): Sql {
        $schema = $this->quoteString($schema ?? 'main');
        return Sql::raw('select group_concat("from") as columns, ')
            ->then($schema)
            ->then(Sql::raw(
                ' as foreign_schema, "table" as foreign_table, group_concat("to") as foreign_columns, on_update, on_delete from (select * from pragma_foreign_key_list(',
            ))
            ->then($this->quoteString($table))
            ->then(Sql::raw(', '))
            ->then($schema)
            ->then(Sql::raw(
                ') order by id desc, seq) group by id, "table", on_update, on_delete',
            ));
    }

    <<__Override>>
    public function compileCreate(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        $sql = (
            $blueprint->temporary
                ? Sql::raw('create temporary table ')
                : Sql::raw('create table ')
        )
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' ('))
            ->then(Sql::join($this->getColumns($blueprint), Sql::raw(', ')))
            ->then(
                $this->addForeignKeys(
                    $this->getCommandsByName($blueprint, 'foreign'),
                ),
            );
        $primary = $this->getCommandByName($blueprint, 'primary');
        if ($primary is nonnull)
            $sql = $sql->then($this->addPrimaryKeys($primary));
        return $sql->then(Sql::raw(')'));
    }

    protected function addForeignKeys(vec<SchemaCommand> $foreignKeys): Sql {
        $sql = Sql::raw('');
        foreach ($foreignKeys as $foreign) {
            invariant(
                $foreign is ForeignKeyDefinition,
                'Expected a foreign key command',
            );
            $sql = $sql->then($this->getForeignKey($foreign));
        }
        return $sql;
    }

    protected function getForeignKey(ForeignKeyDefinition $foreign): Sql {
        return Sql::raw(', foreign key(')
            ->then($this->columnize($foreign->columns))
            ->then(Sql::raw(') references '))
            ->then($this->wrapTable($foreign->on ?? ''))
            ->then(Sql::raw('('))
            ->then($this->columnize(Vec\map($foreign->references, $c ==> $c)))
            ->then(Sql::raw(')'))
            ->then($this->foreignActions($foreign));
    }

    protected function addPrimaryKeys(SchemaCommand $primary): Sql {
        return Sql::raw(', primary key (')
            ->then($this->columnize($primary->columns))
            ->then(Sql::raw(')'));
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
            ->then(Sql::raw(' add column '))
            ->then($this->getColumn($blueprint, $column));
    }

    // Inside create(), the primary key is part of the table definition.
    <<__Override>>
    public function compilePrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return null;
    }

    // A schema-qualified table splits into its schema and name.
    private static function schemaAndTable(
        string $reference,
    ): (?string, string) {
        $segments = Str\split($reference, '.');
        if (C\count($segments) > 2)
            throw new \InvalidArgumentException(
                'Using three-part references is not supported.',
            );
        return C\count($segments) === 2
            ? tuple($segments[0], $segments[1])
            : tuple(null, $segments[0]);
    }

    private function indexSchema(?string $schema): Sql {
        return $schema is null || $schema === ''
            ? Sql::raw('')
            : $this->wrapValue($schema)->then(Sql::raw('.'));
    }

    <<__Override>>
    public function compileUnique(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        list($schema, $table) = self::schemaAndTable($blueprint->getTable());
        return Sql::raw('create unique index ')
            ->then($this->indexSchema($schema))
            ->then($this->wrap($command->index ?? ''))
            ->then(Sql::raw(' on '))
            ->then($this->wrapTable($table))
            ->then(Sql::raw(' ('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        list($schema, $table) = self::schemaAndTable($blueprint->getTable());
        return Sql::raw('create index ')
            ->then($this->indexSchema($schema))
            ->then($this->wrap($command->index ?? ''))
            ->then(Sql::raw(' on '))
            ->then($this->wrapTable($table))
            ->then(Sql::raw(' ('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'The database driver in use does not support spatial indexes.',
        );
    }

    // Inside create(), foreign keys are part of the table definition.
    <<__Override>>
    public function compileForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return null;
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

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileDropAllTables(?string $schema = null): Sql {
        return Sql::raw('delete from ')
            ->then($this->wrapValue($schema ?? 'main'))
            ->then(Sql::raw(
                ".sqlite_master where type in ('table', 'index', 'trigger')",
            ));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileDropAllViews(?string $schema = null): Sql {
        return Sql::raw('delete from ')
            ->then($this->wrapValue($schema ?? 'main'))
            ->then(Sql::raw(".sqlite_master where type in ('view')"));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function compileRebuild(?string $schema = null): Sql {
        return Sql::raw('vacuum ')->then($this->wrapValue($schema ?? 'main'));
    }

    <<__Override>>
    public function compileDropColumn(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        $table = $this->wrapTable($blueprint);
        return Vec\map(
            $this->prefixArray(
                Sql::raw('drop column'),
                $this->wrapArray($command->columns),
            ),
            $column ==> Sql::raw('alter table ')->then($table)
                ->then(Sql::raw(' '))
                ->then($column),
        );
    }

    <<__Override>>
    public function compileDropPrimary(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        return null;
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
        list($schema, $_table) = self::schemaAndTable($blueprint->getTable());
        return Sql::raw('drop index ')
            ->then($this->indexSchema($schema))
            ->then($this->wrap($command->index ?? ''));
    }

    <<__Override>>
    public function compileDropSpatialIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        throw new \RuntimeException(
            'The database driver in use does not support spatial indexes.',
        );
    }

    <<__Override>>
    public function compileDropForeign(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): ?Sql {
        if (C\is_empty($command->columns))
            throw new \RuntimeException(
                'This database driver does not support dropping foreign keys by name.',
            );
        return null;
    }

    <<__Override>>
    public function compileRename(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' rename to '))
            ->then($this->wrapTable($command->to ?? ''));
    }

    <<__Override>>
    public function compileRenameIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): vec<Sql> {
        throw new \RuntimeException(
            'Renaming an SQLite index reads the live index and is not supported; drop and recreate it.',
        );
    }

    <<__Override>>
    public function compileEnableForeignKeyConstraints(): Sql {
        return $this->pragma('foreign_keys', 1);
    }

    <<__Override>>
    public function compileDisableForeignKeyConstraints(): Sql {
        return $this->pragma('foreign_keys', 0);
    }

    // A pragma read, or a write when a value is given. Laravel splices
    // the key and value in; other keys are quoted identifiers here and
    // string values are quoted literals.
    public function pragma(string $key, ?arraykey $value = null): Sql {
        switch ($key) {
            case 'foreign_keys':
                $sql = Sql::raw('pragma foreign_keys');
                break;
            case 'writable_schema':
                $sql = Sql::raw('pragma writable_schema');
                break;
            case 'busy_timeout':
                $sql = Sql::raw('pragma busy_timeout');
                break;
            case 'synchronous':
                $sql = Sql::raw('pragma synchronous');
                break;
            case 'legacy_alter_table':
                $sql = Sql::raw('pragma legacy_alter_table');
                break;
            case 'user_version':
                $sql = Sql::raw('pragma user_version');
                break;
            default:
                $sql = Sql::raw('pragma ')->then(Sql::identifier($key));
        }
        if ($value is null) return $sql;
        return $sql->then(Sql::raw(' = '))
            ->then($value is int ? Sql::integer($value) : Sql::literal($value));
    }

    <<__Override>>
    protected function typeChar(ColumnDefinition $column): Sql {
        return Sql::raw('varchar');
    }

    <<__Override>>
    protected function typeString(ColumnDefinition $column): Sql {
        return Sql::raw('varchar');
    }

    <<__Override>>
    protected function typeTinyText(ColumnDefinition $column): Sql {
        return Sql::raw('text');
    }

    <<__Override>>
    protected function typeText(ColumnDefinition $column): Sql {
        return Sql::raw('text');
    }

    <<__Override>>
    protected function typeMediumText(ColumnDefinition $column): Sql {
        return Sql::raw('text');
    }

    <<__Override>>
    protected function typeLongText(ColumnDefinition $column): Sql {
        return Sql::raw('text');
    }

    <<__Override>>
    protected function typeInteger(ColumnDefinition $column): Sql {
        return Sql::raw('integer');
    }

    <<__Override>>
    protected function typeBigInteger(ColumnDefinition $column): Sql {
        return Sql::raw('integer');
    }

    <<__Override>>
    protected function typeMediumInteger(ColumnDefinition $column): Sql {
        return Sql::raw('integer');
    }

    <<__Override>>
    protected function typeTinyInteger(ColumnDefinition $column): Sql {
        return Sql::raw('integer');
    }

    <<__Override>>
    protected function typeSmallInteger(ColumnDefinition $column): Sql {
        return Sql::raw('integer');
    }

    <<__Override>>
    protected function typeFloat(ColumnDefinition $column): Sql {
        return Sql::raw('float');
    }

    <<__Override>>
    protected function typeDouble(ColumnDefinition $column): Sql {
        return Sql::raw('double');
    }

    <<__Override>>
    protected function typeDecimal(ColumnDefinition $column): Sql {
        return Sql::raw('numeric');
    }

    <<__Override>>
    protected function typeBoolean(ColumnDefinition $column): Sql {
        return Sql::raw('tinyint(1)');
    }

    <<__Override>>
    protected function typeEnum(ColumnDefinition $column): Sql {
        return Sql::raw('varchar check (')
            ->then($this->wrapValue($column->name))
            ->then(Sql::raw(' in ('))
            ->then($this->quoteString($column->allowed))
            ->then(Sql::raw('))'));
    }

    <<__Override>>
    protected function typeJson(ColumnDefinition $column): Sql {
        return ($this->config['use_native_json'] ?? false)
            ? Sql::raw('json')
            : Sql::raw('text');
    }

    <<__Override>>
    protected function typeJsonb(ColumnDefinition $column): Sql {
        return ($this->config['use_native_jsonb'] ?? false)
            ? Sql::raw('jsonb')
            : Sql::raw('text');
    }

    <<__Override>>
    protected function typeDate(ColumnDefinition $column): Sql {
        if ($column->useCurrent)
            $column->default(new Expression(Sql::raw('CURRENT_DATE')));
        return Sql::raw('date');
    }

    <<__Override>>
    protected function typeDateTime(ColumnDefinition $column): Sql {
        return $this->typeTimestamp($column);
    }

    <<__Override>>
    protected function typeDateTimeTz(ColumnDefinition $column): Sql {
        return $this->typeDateTime($column);
    }

    <<__Override>>
    protected function typeTime(ColumnDefinition $column): Sql {
        return Sql::raw('time');
    }

    <<__Override>>
    protected function typeTimeTz(ColumnDefinition $column): Sql {
        return $this->typeTime($column);
    }

    <<__Override>>
    protected function typeTimestamp(ColumnDefinition $column): Sql {
        if ($column->useCurrent)
            $column->default(new Expression(Sql::raw('CURRENT_TIMESTAMP')));
        return Sql::raw('datetime');
    }

    <<__Override>>
    protected function typeTimestampTz(ColumnDefinition $column): Sql {
        return $this->typeTimestamp($column);
    }

    <<__Override>>
    protected function typeYear(ColumnDefinition $column): Sql {
        if ($column->useCurrent)
            $column->default(new Expression(
                Sql::raw("(CAST(strftime('%%Y', 'now') AS INTEGER))"),
            ));
        return $this->typeInteger($column);
    }

    <<__Override>>
    protected function typeBinary(ColumnDefinition $column): Sql {
        return Sql::raw('blob');
    }

    <<__Override>>
    protected function typeUuid(ColumnDefinition $column): Sql {
        return Sql::raw('varchar');
    }

    <<__Override>>
    protected function typeIpAddress(ColumnDefinition $column): Sql {
        return Sql::raw('varchar');
    }

    <<__Override>>
    protected function typeMacAddress(ColumnDefinition $column): Sql {
        return Sql::raw('varchar');
    }

    <<__Override>>
    protected function typeGeometry(ColumnDefinition $column): Sql {
        return Sql::raw('geometry');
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
            case 'Nullable':
                return $this->modifyNullable($blueprint, $column);
            case 'Default':
                return $this->modifyDefault($blueprint, $column);
            case 'Increment':
                return $this->modifyIncrement($blueprint, $column);
            case 'Collate':
                return $this->modifyCollate($blueprint, $column);
            default:
                return null;
        }
    }

    protected function modifyVirtualAs(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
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
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $storedAs = $column->storedAs;
        return $storedAs is null
            ? null
            : Sql::raw(' as (')->then($this->getValue($storedAs))
                ->then(Sql::raw(') stored'));
    }

    protected function modifyNullable(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        if ($column->virtualAs is null && $column->storedAs is null)
            return $column->nullable === true ? null : Sql::raw(' not null');
        return $column->nullable === false ? Sql::raw(' not null') : null;
    }

    protected function modifyDefault(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $default = $column->default;
        if (
            $default is null ||
            $column->virtualAs is nonnull ||
            $column->storedAs is nonnull
        ) return null;
        return Sql::raw(' default ')->then($this->getDefaultValue($default));
    }

    protected function modifyIncrement(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        return
            C\contains($this->serials, $column->type) && $column->autoIncrement
                ? Sql::raw(' primary key autoincrement')
                : null;
    }

    protected function modifyCollate(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        Blueprint $blueprint,
        ColumnDefinition $column,
    ): ?Sql {
        $collation = $column->collation;
        return $collation is null
            ? null
            : Sql::raw(' collate ')->then(Sql::literal($collation));
    }
}
