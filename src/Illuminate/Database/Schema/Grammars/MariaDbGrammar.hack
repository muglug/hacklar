namespace Illuminate\Database\Schema\Grammars;

use type HackCompat\Database\SchemaCommand;
use type Illuminate\Database\Schema\{Blueprint, ColumnDefinition};
use type Hacklar\Sql;

/**
 * Laravel's MariaDB schema grammar, for MariaDB 10.7 and later (native
 * uuid type and RENAME COLUMN). The JSON column check builds the quoted
 * column name with char(96) rather than a backtick literal. Vector indexes
 * take only Laravel's default "M=6 DISTANCE=cosine" options.
 */
final class MariaDbGrammar extends MySqlGrammar {
    <<__Override>>
    public function compileColumns(?string $schema, string $table): Sql {
        return Sql::raw('select c.column_name as name, ')
            ->then(
                self::jsonColumnType(Sql::raw('c.data_type) as type_name, ')),
            )
            ->then(self::jsonColumnType(Sql::raw('c.column_type) as type, ')))
            ->then(Sql::raw(
                'c.collation_name as collation, c.is_nullable as nullable, c.column_default as ',
            ))
            ->then(Sql::identifier('default'))
            ->then(Sql::raw(
                ', c.column_comment as comment, c.generation_expression as expression, c.extra as extra from information_schema.columns c where c.table_schema = ',
            ))
            ->then(
                $schema is null || $schema === ''
                    ? Sql::raw('schema()')
                    : $this->quoteString($schema),
            )
            ->then(Sql::raw(' and c.table_name = '))
            ->then($this->quoteString($table))
            ->then(Sql::raw(' order by c.ordinal_position asc'));
    }

    // Laravel's check for a longtext column constrained by json_valid(),
    // reported as json; string literals are bound for MySQL's native
    // query format.
    private static function jsonColumnType(Sql $otherwise): Sql {
        return Sql::raw('if(c.data_type = ')
            ->then(Sql::literal('longtext'))
            ->then(Sql::raw(
                ' and exists (select 1 from information_schema.check_constraints k where k.constraint_schema = c.table_schema and k.table_name = c.table_name and k.check_clause = concat(',
            ))
            ->then(Sql::literal('json_valid('))
            ->then(Sql::raw(
                ', char(96), replace(c.column_name, char(96), concat(char(96), char(96))), char(96), ',
            ))
            ->then(Sql::literal(')'))
            ->then(Sql::raw(')), '))
            ->then(Sql::literal('json'))
            ->then(Sql::raw(', '))
            ->then($otherwise);
    }

    <<__Override>>
    protected function typeUuid(ColumnDefinition $_column): Sql {
        return Sql::raw('uuid');
    }

    <<__Override>>
    protected function typeGeometry(ColumnDefinition $column): Sql {
        $sql = self::geometrySubtype($column->subtype);
        $srid = $column->srid;
        return $srid is null || $srid === 0
            ? $sql
            : $sql->then(Sql::raw(' ref_system_id='))
                ->then(Sql::integer($srid));
    }

    <<__Override>>
    public function compileVectorIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        $options = $command->operatorClass;
        invariant(
            $options is null || $options === 'M=6 DISTANCE=cosine',
            'Unsupported vector index options',
        );
        $lock = $command->lock;
        return Sql::raw('alter table ')
            ->then($this->wrapTable($blueprint))
            ->then(Sql::raw(' add vector index '))
            ->then($this->wrap($command->index ?? ''))
            ->then(Sql::raw('('))
            ->then($this->columnize($command->columns))
            ->then(Sql::raw(') '))
            ->then(
                $options is null
                    ? Sql::raw('')
                    : Sql::raw('M=6 DISTANCE=cosine'),
            )
            ->then($lock is null ? Sql::raw('') : self::lockMode($lock));
    }

    <<__Override>>
    public function compileDropVectorIndex(
        Blueprint $blueprint,
        SchemaCommand $command,
    ): Sql {
        return $this->compileDropIndex($blueprint, $command);
    }
}
