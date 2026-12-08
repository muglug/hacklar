namespace HackCompat\Database;

use namespace HH\Lib\Vec;

/**
 * A schema blueprint command. Laravel's commands are Fluent instances with
 * arbitrary attributes; here they are typed objects with the attributes the
 * SQLite and MySQL grammars read. Index and foreign key commands are the
 * IndexDefinition and ForeignKeyDefinition subclasses. Fluent's attribute
 * API comes from HackCompat\Support\FluentAttributes; the PostgreSQL
 * deferrable and initiallyImmediate modifiers are stored for parity and
 * ignored by the SQLite and MySQL grammars, as Laravel's ignore them.
 */
<<__Sealed(
    \Illuminate\Database\Schema\IndexDefinition::class,
    \Illuminate\Database\Schema\ForeignKeyDefinition::class,
)>>
class SchemaCommand implements \JsonSerializable {
    use \HackCompat\Support\FluentAttributes;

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
    public ?bool $deferrable = null;
    public ?bool $initiallyImmediate = null;

    public function __construct(public string $name) {}

    <<__Override>>
    protected function typedAttributes()[]: dict<string, mixed> {
        return self::presentAttributes(dict[
            'name' => $this->name,
            'shouldBeSkipped' => $this->shouldBeSkipped ?: null,
            'index' => $this->index,
            'columns' => $this->columns,
            'algorithm' => $this->algorithm,
            'operatorClass' => $this->operatorClass,
            'from' => $this->from,
            'to' => $this->to,
            'column' => $this->column,
            'comment' => $this->comment,
            'instant' => $this->instant ?: null,
            'inplace' => $this->inplace ?: null,
            'lock' => $this->lock,
            'deferrable' => $this->deferrable,
            'initiallyImmediate' => $this->initiallyImmediate,
        ]);
    }

    <<__Override>>
    protected function setTypedAttribute(string $key, mixed $value): bool {
        switch ($key) {
            case 'name':
                $this->name = $value as string;
                return true;
            case 'shouldBeSkipped':
                $this->shouldBeSkipped = $value as ?bool ?? false;
                return true;
            case 'index':
                $this->index = $value as ?string;
                return true;
            case 'columns':
                $this->columns = $value is null
                    ? vec[]
                    : Vec\map(
                        $value as Traversable<_>,
                        $column ==> $column
                            is \Illuminate\Contracts\Database\Query\Expression
                            ? $column
                            : $column as string,
                    );
                return true;
            case 'algorithm':
                $this->algorithm = $value as ?string;
                return true;
            case 'operatorClass':
                $this->operatorClass = $value as ?string;
                return true;
            case 'from':
                $this->from = $value as ?string;
                return true;
            case 'to':
                $this->to = $value as ?string;
                return true;
            case 'column':
                $this->column = $value
                    as ?\Illuminate\Database\Schema\ColumnDefinition;
                return true;
            case 'comment':
                $this->comment = $value as ?string;
                return true;
            case 'instant':
                $this->instant = $value as ?bool ?? false;
                return true;
            case 'inplace':
                $this->inplace = $value as ?bool ?? false;
                return true;
            case 'lock':
                $this->lock = $value as ?string;
                return true;
            case 'deferrable':
                $this->deferrable = $value as ?bool;
                return true;
            case 'initiallyImmediate':
                $this->initiallyImmediate = $value as ?bool;
                return true;
            default:
                return false;
        }
    }

    // Laravel's new Fluent($attributes) for a command: the name attribute
    // is required.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function make(
        KeyedTraversable<arraykey, mixed> $attributes = dict[],
    ): SchemaCommand {
        $attributes = dict($attributes);
        $command = new SchemaCommand(($attributes['name'] ?? null) as string);
        return $command->fill($attributes);
    }

    // A deferrable constraint (PostgreSQL).
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function deferrable(bool $value = true): this {
        $this->deferrable = $value;
        return $this;
    }

    // The default time to check the constraint (PostgreSQL).
    public function initiallyImmediate(bool $value = true): this {
        $this->initiallyImmediate = $value;
        return $this;
    }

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
