namespace Illuminate\Database\Schema;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Database\SchemaCommand;

/**
 * Laravel's BlueprintState: an existing table's columns, primary key,
 * indexes and foreign keys, read from the schema builder and updated by
 * each command of a blueprint, for SQLite's table rebuild. Reading the
 * schema is async, so create() builds the state where Laravel's
 * constructor does. Columns are ColumnDefinitions of the reported type;
 * their defaults stay unset, as a reported default is runtime SQL text,
 * which a checked fragment cannot carry. Foreign keys keep the shape the
 * schema builder reports. The SQLite grammar does not yet rebuild tables
 * from it (see Blueprint).
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class BlueprintState {
    private function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected Blueprint $blueprint,
        protected vec<ColumnDefinition> $columns,
        protected ?SchemaCommand $primaryKey,
        protected vec<SchemaCommand> $indexes,
        protected vec<SchemaForeignKey> $foreignKeys,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static async function create(
        Blueprint $blueprint,
        \Illuminate\Database\Connection $connection,
    ): Awaitable<BlueprintState> {
        $schema = $connection->getSchemaBuilder();
        $table = $blueprint->getTable();
        $columns = Vec\map(
            await $schema->getColumns($table),
            $column ==> {
                $definition =
                    new ColumnDefinition($column['type_name'], $column['name']);
                $definition->nullable = $column['nullable'];
                $definition->autoIncrement = $column['auto_increment'];
                $definition->collation = $column['collation'];
                $definition->comment = $column['comment'];
                return $definition;
            },
        );
        $primary = null;
        $indexes = vec[];
        foreach (await $schema->getIndexes($table) as $index) {
            $command = new SchemaCommand(
                $index['primary']
                    ? 'primary'
                    : ($index['unique'] ? 'unique' : 'index'),
            );
            $command->index = $index['name'];
            $command->columns = $index['columns'];
            if ($index['primary']) {
                $primary ??= $command;
            } else {
                $indexes[] = $command;
            }
        }
        return new BlueprintState(
            $blueprint,
            $columns,
            $primary,
            $indexes,
            await $schema->getForeignKeys($table),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPrimaryKey(): ?SchemaCommand {
        return $this->primaryKey;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getColumns(): vec<ColumnDefinition> {
        return $this->columns;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getIndexes(): vec<SchemaCommand> {
        return $this->indexes;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getForeignKeys(): vec<SchemaForeignKey> {
        return $this->foreignKeys;
    }

    // Applies one blueprint command to the state.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function update(SchemaCommand $command): void {
        switch ($command->name) {
            case 'add':
                $column = $command->column;
                if ($column is nonnull) $this->columns[] = $column;
                break;
            case 'change':
                $changed = $command->column;
                if ($changed is nonnull)
                    $this->columns = Vec\map(
                        $this->columns,
                        $column ==> $column->name === $changed->name
                            ? $changed
                            : $column,
                    );
                break;
            case 'renameColumn':
                $from = $command->from ?? '';
                $to = $command->to ?? '';
                $column = C\find($this->columns, $c ==> $c->name === $from);
                if ($column is nonnull) $column->name = $to;
                $rename = (vec<\Illuminate\Database\GrammarValue> $columns) ==>
                    Vec\map(
                        $columns,
                        $name ==> $name is string
                            ? Str\replace($name, $from, $to)
                            : $name,
                    );
                $primary = $this->primaryKey;
                if ($primary is nonnull)
                    $primary->columns = $rename($primary->columns);
                foreach ($this->indexes as $index)
                    $index->columns = $rename($index->columns);
                $this->foreignKeys = Vec\map(
                    $this->foreignKeys,
                    $foreignKey ==> {
                        $foreignKey['columns'] = Vec\map(
                            $foreignKey['columns'],
                            $name ==> Str\replace($name, $from, $to),
                        );
                        return $foreignKey;
                    },
                );
                break;
            case 'dropColumn':
                $dropped = $command->columns;
                $this->columns = Vec\filter(
                    $this->columns,
                    $column ==> !C\contains($dropped, $column->name),
                );
                break;
            case 'primary':
                $this->primaryKey = $command;
                break;
            case 'unique':
            case 'index':
                $this->indexes[] = $command;
                break;
            case 'renameIndex':
                $index = C\find(
                    $this->indexes,
                    $index ==> $index->index === $command->from,
                );
                if ($index is nonnull) $index->index = $command->to;
                break;
            case 'dropPrimary':
                $this->primaryKey = null;
                break;
            case 'dropIndex':
            case 'dropUnique':
                $this->indexes = Vec\filter(
                    $this->indexes,
                    $index ==> $index->index !== $command->index,
                );
                break;
            case 'dropForeign':
                $this->foreignKeys = Vec\filter(
                    $this->foreignKeys,
                    $foreignKey ==>
                        $foreignKey['columns'] !== $command->columns,
                );
                break;
            default:
                break;
        }
    }
}
