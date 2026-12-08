namespace Illuminate\Database\Console;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Schema\{Builder, SchemaColumn, SchemaIndex};
use type Illuminate\Support\Number;
use type HackCompat\Console\Components;

type InspectedColumn = shape(
    'column' => string,
    'attributes' => vec<string>,
    'default' => ?string,
    'type' => string,
);
type InspectedIndex = shape(
    'name' => string,
    'columns' => vec<string>,
    'attributes' => vec<string>,
);
type InspectedForeignKey = shape(
    'name' => ?string,
    'columns' => vec<string>,
    'foreign_schema' => ?string,
    'foreign_table' => string,
    'foreign_columns' => vec<string>,
    'on_update' => string,
    'on_delete' => string,
);

/**
 * Laravel's db:table. Without a table argument it asks for one, offering
 * the table names (Laravel's search prompt filters as you type).
 */
final class TableCommand extends DatabaseInspectionCommand {
    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db:table [TABLE] [--database=NAME] [--json]',
            0,
            1,
            dict[
                'database' => \Hacklar\OptionType::VALUE,
                'json' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $connection = $this->resolveConnection($this->option('database'));
        $schema = $connection->getSchemaBuilder();
        $tables = dict[];
        foreach (await $schema->getTables() as $table)
            $tables[$table['schema_qualified_name']] = $table;
        $tableName = $this->argument(0);
        if ($tableName is null || $tableName === '')
            $tableName = await $this->choice(
                'Which table would you like to inspect?',
                Vec\keys($tables),
            );
        $table = $tables[$tableName] ?? null;
        if ($table is null) {
            $current = await $schema->getCurrentSchemaListing();
            if ($current is null)
                $current = Vec\filter_nulls(
                    vec[await $schema->getCurrentSchemaName()],
                );
            $matches = Vec\sort_by(
                Vec\filter(vec($tables), $t ==> $t['name'] === $tableName),
                $t ==> C\find_key($current, $s ==> $s === $t['schema']) ??
                    \PHP_INT_MAX,
            );
            $table = C\first($matches);
        }
        if ($table is null) {
            $this->fail('Table ['.$tableName.'] doesn\'t exist.');
        }
        $qualified = $table['schema_qualified_name'];
        $columns = await $this->columns($schema, $qualified);
        $indexes = await $this->indexes($schema, $qualified);
        $foreignKeys = await $this->foreignKeys($schema, $qualified);
        $summary = shape(
            'schema' => $table['schema'],
            'name' => $table['name'],
            'schema_qualified_name' => $qualified,
            'columns' => C\count($columns),
            'size' => $table['size'],
            'comment' => $table['comment'],
            'collation' => $table['collation'],
            'engine' => $table['engine'],
        );
        if ($this->hasOption('json')) {
            await $this->getOutput()->writeln((string)\json_encode(dict[
                'table' => $summary,
                'columns' => $columns,
                'indexes' => $indexes,
                'foreign_keys' => $foreignKeys,
            ]));
            return;
        }
        await $this->displayForCli($summary, $columns, $indexes, $foreignKeys);
    }

    protected async function columns(
        Builder $schema,
        string $table,
    ): Awaitable<vec<InspectedColumn>> {
        return Vec\map(
            await $schema->getColumns($table),
            $column ==> shape(
                'column' => $column['name'],
                'attributes' => $this->getAttributesForColumn($column),
                'default' => $column['default'],
                'type' => $column['type'],
            ),
        );
    }

    protected function getAttributesForColumn(
        SchemaColumn $column,
    ): vec<string> {
        return Vec\filter(
            Vec\filter_nulls(vec[
                $column['type_name'],
                $column['generation']['type'] ?? null,
                $column['auto_increment'] ? 'autoincrement' : null,
                $column['nullable'] ? 'nullable' : null,
                $column['collation'],
            ]),
            $attribute ==> $attribute !== '',
        );
    }

    protected async function indexes(
        Builder $schema,
        string $table,
    ): Awaitable<vec<InspectedIndex>> {
        return Vec\map(
            await $schema->getIndexes($table),
            $index ==> shape(
                'name' => $index['name'],
                'columns' => $index['columns'],
                'attributes' => $this->getAttributesForIndex($index),
            ),
        );
    }

    protected function getAttributesForIndex(SchemaIndex $index): vec<string> {
        return Vec\filter(
            Vec\filter_nulls(vec[
                $index['type'],
                C\count($index['columns']) > 1 ? 'compound' : null,
                $index['unique'] && !$index['primary'] ? 'unique' : null,
                $index['primary'] ? 'primary' : null,
            ]),
            $attribute ==> $attribute !== '',
        );
    }

    protected async function foreignKeys(
        Builder $schema,
        string $table,
    ): Awaitable<vec<InspectedForeignKey>> {
        return Vec\map(
            await $schema->getForeignKeys($table),
            $foreignKey ==> shape(
                'name' => $foreignKey['name'],
                'columns' => $foreignKey['columns'],
                'foreign_schema' => $foreignKey['foreign_schema'],
                'foreign_table' => $foreignKey['foreign_table'],
                'foreign_columns' => $foreignKey['foreign_columns'],
                'on_update' => $foreignKey['on_update'],
                'on_delete' => $foreignKey['on_delete'],
            ),
        );
    }

    protected async function displayForCli(
        shape(
            'schema' => ?string,
            'name' => string,
            'schema_qualified_name' => string,
            'columns' => int,
            'size' => ?int,
            'comment' => ?string,
            'collation' => ?string,
            'engine' => ?string,
        ) $table,
        vec<InspectedColumn> $columns,
        vec<InspectedIndex> $indexes,
        vec<InspectedForeignKey> $foreignKeys,
    ): Awaitable<void> {
        $output = $this->getOutput();
        await $this->newLine();
        $comment = $table['comment'];
        await Components::twoColumnDetail(
            $output,
            $table['schema_qualified_name'],
            $comment is nonnull && $comment !== '' ? $comment : null,
        );
        await Components::twoColumnDetail(
            $output,
            'Columns',
            (string)$table['columns'],
        );
        $size = $table['size'];
        if ($size is nonnull)
            await Components::twoColumnDetail(
                $output,
                'Size',
                Number::fileSize($size, 2),
            );
        $engine = $table['engine'];
        if ($engine is nonnull && $engine !== '')
            await Components::twoColumnDetail($output, 'Engine', $engine);
        $collation = $table['collation'];
        if ($collation is nonnull && $collation !== '')
            await Components::twoColumnDetail($output, 'Collation', $collation);
        await $this->newLine();
        if (!C\is_empty($columns)) {
            await Components::twoColumnDetail($output, 'Column', 'Type');
            foreach ($columns as $column) {
                $default = $column['default'];
                await Components::twoColumnDetail(
                    $output,
                    $column['column'].' '.Str\join($column['attributes'], ', '),
                    ($default is nonnull ? $default.' ' : '').$column['type'],
                );
            }
            await $this->newLine();
        }
        if (!C\is_empty($indexes)) {
            await Components::twoColumnDetail($output, 'Index');
            foreach ($indexes as $index)
                await Components::twoColumnDetail(
                    $output,
                    $index['name'].' '.Str\join($index['columns'], ', '),
                    Str\join($index['attributes'], ', '),
                );
            await $this->newLine();
        }
        if (!C\is_empty($foreignKeys)) {
            await Components::twoColumnDetail(
                $output,
                'Foreign Key',
                'On Update / On Delete',
            );
            foreach ($foreignKeys as $foreignKey)
                await Components::twoColumnDetail(
                    $output,
                    ($foreignKey['name'] ?? '').
                    ' '.
                    Str\join($foreignKey['columns'], ', ').
                    ' references '.
                    Str\join($foreignKey['foreign_columns'], ', ').
                    ' on '.
                    $foreignKey['foreign_table'],
                    $foreignKey['on_update'].' / '.$foreignKey['on_delete'],
                );
            await $this->newLine();
        }
    }
}
