namespace Illuminate\Database\Schema;

use namespace HH\Lib\{Dict, Str};

final class ForeignIdColumnDefinition extends ColumnDefinition {
    public ?string $table = null;
    public ?string $referencesModelColumn = null;

    public function __construct(
        protected Blueprint $blueprint,
        string $type,
        string $name,
    ) {
        parent::__construct($type, $name);
    }

    <<__Override>>
    protected function typedAttributes()[]: dict<string, mixed> {
        return parent::typedAttributes()
            |> Dict\merge($$, self::presentAttributes(dict[
                'table' => $this->table,
                'referencesModelColumn' => $this->referencesModelColumn,
            ]));
    }

    <<__Override>>
    protected function setTypedAttribute(string $key, mixed $value): bool {
        switch ($key) {
            case 'table':
                $this->table = $value as ?string;
                return true;
            case 'referencesModelColumn':
                $this->referencesModelColumn = $value as ?string;
                return true;
            default:
                return parent::setTypedAttribute($key, $value);
        }
    }

    // The table conventionally referenced, set by foreignIdFor().
    public function table(string $table): this {
        $this->table = $table;
        return $this;
    }

    public function referencesModelColumn(string $column): this {
        $this->referencesModelColumn = $column;
        return $this;
    }

    /**
     * A foreign key on this column referencing the "id" column of the
     * conventionally related table: user_id references users.id.
     */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function constrained(
        ?string $table = null,
        ?string $column = null,
        ?string $indexName = null,
    ): ForeignKeyDefinition {
        $table ??= $this->table;
        $column ??= $this->referencesModelColumn ?? 'id';
        return $this->references($column, $indexName)
            ->on(
                $table ??
                    \Illuminate\Support\Str::plural(
                        Str\contains($this->name, '_'.$column)
                            ? \Illuminate\Support\Str::beforeLast(
                                $this->name,
                                '_'.$column,
                            )
                            : $this->name,
                    ),
            );
    }

    public function references(
        string $column,
        ?string $indexName = null,
    ): ForeignKeyDefinition {
        return $this->blueprint
            ->foreign($this->name, $indexName)
            ->references($column);
    }
}
