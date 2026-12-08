namespace HackCompat\Database;

/**
 * A schema blueprint command. Laravel's commands are Fluent instances with
 * arbitrary attributes; here they are typed objects with the attributes the
 * SQLite and MySQL grammars read. Index and foreign key commands are the
 * IndexDefinition and ForeignKeyDefinition subclasses.
 */
<<__Sealed(
    \Illuminate\Database\Schema\IndexDefinition::class,
    \Illuminate\Database\Schema\ForeignKeyDefinition::class,
)>>
class SchemaCommand {
    public bool $shouldBeSkipped = false;
    public ?string $index = null;
    public vec<\Illuminate\Database\GrammarValue> $columns = vec[];
    public ?string $algorithm = null;
    public ?string $operatorClass = null;
    public ?string $from = null;
    public ?string $to = null;
    public ?\Illuminate\Database\Schema\ColumnDefinition $column = null;
    public ?string $comment = null;
    public bool $instant = false;
    public bool $inplace = false;
    public ?string $lock = null;

    public function __construct(public string $name) {}

    // Laravel's fluent instant(), inplace() and lock() modifiers for MySQL
    // DDL.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function instant(bool $value = true): this {
        $this->instant = $value;
        return $this;
    }

    public function inplace(bool $value = true): this {
        $this->inplace = $value;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function lock(string $value): this {
        $this->lock = $value;
        return $this;
    }
}
