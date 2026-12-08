namespace Illuminate\Database\Schema;

use namespace HH\Lib\Vec;
use type HackCompat\Database\{ColumnDefault, GeneratedAs, IndexFlag, SqlValue};
use type Illuminate\Contracts\Database\Query\Expression;

/**
 * Laravel's column definition. Laravel's is a Fluent whose modifiers are
 * magic calls; here each attribute is a typed property and each modifier an
 * explicit method. Generated column, raw column and raw default SQL must be
 * an Expression (a checked \Hacklar\Sql), since raw SQL is never built from
 * runtime strings. The PostgreSQL and SQL Server modifiers (always,
 * generatedAs, persisted, using) are stored for parity; the SQLite and MySQL
 * grammars ignore them, as Laravel's do.
 *
 * Fluent's attribute API (get, set, toArray, ...) comes from
 * HackCompat\Support\FluentAttributes over the typed properties. Laravel's
 * constructor takes an attribute array; this one takes the type and name,
 * and make() builds a column from attributes.
 */
<<__Sealed(ForeignIdColumnDefinition::class)>>
class ColumnDefinition implements \JsonSerializable {
    use \HackCompat\Support\FluentAttributes;

    public ?int $length = null;
    public bool $autoIncrement = false;
    public bool $unsigned = false;
    public ?int $precision = null;
    public ?int $total = null;
    public ?int $places = null;
    public vec<string> $allowed = vec[];
    public bool $fixed = false;
    public ?string $subtype = null;
    public ?int $srid = null;
    public ?Expression $expression = null;
    public ?int $dimensions = null;
    public ?Expression $definition = null;
    public ?bool $nullable = null;
    public ?ColumnDefault $default = null;
    public ?string $after = null;
    public bool $first = false;
    public bool $change = false;
    public ?string $charset = null;
    public ?string $collation = null;
    public ?string $comment = null;
    public ?IndexFlag $primary = null;
    public ?IndexFlag $unique = null;
    public ?IndexFlag $index = null;
    public ?IndexFlag $fulltext = null;
    public ?IndexFlag $spatialIndex = null;
    public ?IndexFlag $vectorIndex = null;
    public ?SqlValue $storedAs = null;
    public ?SqlValue $virtualAs = null;
    public bool $useCurrent = false;
    public bool $useCurrentOnUpdate = false;
    public ?SqlValue $onUpdate = null;
    public bool $invisible = false;
    public ?int $startingValue = null;
    public bool $instant = false;
    public ?string $lock = null;
    public ?string $renameTo = null;
    public bool $always = false;
    public ?GeneratedAs $generatedAs = null;
    public bool $persisted = false;
    public ?SqlValue $using = null;

    public function __construct(public string $type, public string $name) {}

    // Laravel's new ColumnDefinition($attributes): the type and name
    // attributes are required here.
    public static function make(
        KeyedTraversable<arraykey, mixed> $attributes = dict[],
    ): ColumnDefinition {
        $attributes = dict($attributes);
        $column = new ColumnDefinition(
            ($attributes['type'] ?? null) as string,
            ($attributes['name'] ?? null) as string,
        );
        return $column->fill($attributes);
    }

    <<__Override>>
    protected function typedAttributes()[]: dict<string, mixed> {
        return self::presentAttributes(dict[
            'type' => $this->type,
            'name' => $this->name,
            'length' => $this->length,
            'autoIncrement' => $this->autoIncrement ?: null,
            'unsigned' => $this->unsigned ?: null,
            'precision' => $this->precision,
            'total' => $this->total,
            'places' => $this->places,
            'allowed' => $this->allowed,
            'fixed' => $this->fixed ?: null,
            'subtype' => $this->subtype,
            'srid' => $this->srid,
            'expression' => $this->expression,
            'dimensions' => $this->dimensions,
            'definition' => $this->definition,
            'nullable' => $this->nullable,
            'default' => $this->default,
            'after' => $this->after,
            'first' => $this->first ?: null,
            'change' => $this->change ?: null,
            'charset' => $this->charset,
            'collation' => $this->collation,
            'comment' => $this->comment,
            'primary' => $this->primary,
            'unique' => $this->unique,
            'index' => $this->index,
            'fulltext' => $this->fulltext,
            'spatialIndex' => $this->spatialIndex,
            'vectorIndex' => $this->vectorIndex,
            'storedAs' => $this->storedAs,
            'virtualAs' => $this->virtualAs,
            'useCurrent' => $this->useCurrent ?: null,
            'useCurrentOnUpdate' => $this->useCurrentOnUpdate ?: null,
            'onUpdate' => $this->onUpdate,
            'invisible' => $this->invisible ?: null,
            'startingValue' => $this->startingValue,
            'instant' => $this->instant ?: null,
            'lock' => $this->lock,
            'renameTo' => $this->renameTo,
            'always' => $this->always ?: null,
            'generatedAs' => $this->generatedAs,
            'persisted' => $this->persisted ?: null,
            'using' => $this->using,
        ]);
    }

    <<__Override>>
    protected function setTypedAttribute(string $key, mixed $value): bool {
        switch ($key) {
            case 'type':
                $this->type = $value as string;
                return true;
            case 'name':
                $this->name = $value as string;
                return true;
            case 'length':
                $this->length = $value as ?int;
                return true;
            case 'autoIncrement':
                $this->autoIncrement = $value as ?bool ?? false;
                return true;
            case 'unsigned':
                $this->unsigned = $value as ?bool ?? false;
                return true;
            case 'precision':
                $this->precision = $value as ?int;
                return true;
            case 'total':
                $this->total = $value as ?int;
                return true;
            case 'places':
                $this->places = $value as ?int;
                return true;
            case 'allowed':
                $this->allowed = $value is null
                    ? vec[]
                    : Vec\map(
                        $value as Traversable<_>,
                        $item ==> $item as string,
                    );
                return true;
            case 'fixed':
                $this->fixed = $value as ?bool ?? false;
                return true;
            case 'subtype':
                $this->subtype = $value as ?string;
                return true;
            case 'srid':
                $this->srid = $value as ?int;
                return true;
            case 'expression':
                $this->expression = $value as ?Expression;
                return true;
            case 'dimensions':
                $this->dimensions = $value as ?int;
                return true;
            case 'definition':
                $this->definition = $value as ?Expression;
                return true;
            case 'nullable':
                $this->nullable = $value as ?bool;
                return true;
            case 'default':
                $this->default = self::columnDefault($value);
                return true;
            case 'after':
                $this->after = $value as ?string;
                return true;
            case 'first':
                $this->first = $value as ?bool ?? false;
                return true;
            case 'change':
                $this->change = $value as ?bool ?? false;
                return true;
            case 'charset':
                $this->charset = $value as ?string;
                return true;
            case 'collation':
                $this->collation = $value as ?string;
                return true;
            case 'comment':
                $this->comment = $value as ?string;
                return true;
            case 'primary':
                $this->primary = self::indexFlag($value);
                return true;
            case 'unique':
                $this->unique = self::indexFlag($value);
                return true;
            case 'index':
                $this->index = self::indexFlag($value);
                return true;
            case 'fulltext':
                $this->fulltext = self::indexFlag($value);
                return true;
            case 'spatialIndex':
                $this->spatialIndex = self::indexFlag($value);
                return true;
            case 'vectorIndex':
                $this->vectorIndex = self::indexFlag($value);
                return true;
            case 'storedAs':
                $this->storedAs = self::sqlValue($value);
                return true;
            case 'virtualAs':
                $this->virtualAs = self::sqlValue($value);
                return true;
            case 'useCurrent':
                $this->useCurrent = $value as ?bool ?? false;
                return true;
            case 'useCurrentOnUpdate':
                $this->useCurrentOnUpdate = $value as ?bool ?? false;
                return true;
            case 'onUpdate':
                $this->onUpdate = self::sqlValue($value);
                return true;
            case 'invisible':
                $this->invisible = $value as ?bool ?? false;
                return true;
            case 'startingValue':
                $this->startingValue = $value as ?int;
                return true;
            case 'instant':
                $this->instant = $value as ?bool ?? false;
                return true;
            case 'lock':
                $this->lock = $value as ?string;
                return true;
            case 'renameTo':
                $this->renameTo = $value as ?string;
                return true;
            case 'always':
                $this->always = $value as ?bool ?? false;
                return true;
            case 'generatedAs':
                $this->generatedAs = self::generatedAsValue($value);
                return true;
            case 'persisted':
                $this->persisted = $value as ?bool ?? false;
                return true;
            case 'using':
                $this->using = self::sqlValue($value);
                return true;
            default:
                return false;
        }
    }

    private static function indexFlag(mixed $value): ?IndexFlag {
        if ($value is null || $value is bool || $value is string) return $value;
        throw new \InvalidArgumentException('An index flag is a bool or name.');
    }

    private static function sqlValue(mixed $value): ?SqlValue {
        if ($value is null || $value is \Hacklar\Sql || $value is Expression)
            return $value;
        throw new \InvalidArgumentException(
            'A generated column expression is a Sql or Expression.',
        );
    }

    private static function generatedAsValue(mixed $value): ?GeneratedAs {
        if (
            $value is null ||
            $value is bool ||
            $value is \Hacklar\Sql ||
            $value is Expression
        )
            return $value;
        throw new \InvalidArgumentException(
            'An identity is true or a Sql or Expression.',
        );
    }

    private static function columnDefault(mixed $value): ?ColumnDefault {
        if (
            $value is null ||
            $value is string ||
            $value is int ||
            $value is float ||
            $value is bool ||
            $value is Expression
        )
            return $value;
        throw new \InvalidArgumentException(
            'A column default is a scalar or Expression.',
        );
    }

    // Used as a modifier for generatedAs() (PostgreSQL).
    public function always(bool $value = true): this {
        $this->always = $value;
        return $this;
    }

    // A SQL compliant identity column (PostgreSQL): true for the default
    // sequence options, or the options expression.
    public function generatedAs(GeneratedAs $expression = true): this {
        $this->generatedAs = $expression;
        return $this;
    }

    // Mark the computed generated column as persistent (SQL Server).
    public function persisted(): this {
        $this->persisted = true;
        return $this;
    }

    // A casting expression for a changed column (PostgreSQL).
    public function using(SqlValue $expression): this {
        $this->using = $expression;
        return $this;
    }

    // Place the column after another column (MySQL).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function after(?string $column): this {
        $this->after = $column;
        return $this;
    }

    public function autoIncrement(): this {
        $this->autoIncrement = true;
        return $this;
    }

    public function change(): this {
        $this->change = true;
        return $this;
    }

    public function charset(string $charset): this {
        $this->charset = $charset;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function collation(string $collation): this {
        $this->collation = $collation;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function comment(string $comment): this {
        $this->comment = $comment;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function default(?ColumnDefault $value): this {
        $this->default = $value;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function first(): this {
        $this->first = true;
        return $this;
    }

    // Set the starting value of an auto-incrementing column (MySQL).
    public function from(int $startingValue): this {
        $this->startingValue = $startingValue;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function startingValue(int $startingValue): this {
        return $this->from($startingValue);
    }

    public function fulltext(IndexFlag $indexName = true): this {
        $this->fulltext = $indexName;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function index(IndexFlag $indexName = true): this {
        $this->index = $indexName;
        return $this;
    }

    public function instant(): this {
        $this->instant = true;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function invisible(): this {
        $this->invisible = true;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function lock(string $value): this {
        $this->lock = $value;
        return $this;
    }

    public function nullable(bool $value = true): this {
        $this->nullable = $value;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function primary(IndexFlag $value = true): this {
        $this->primary = $value;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function spatialIndex(IndexFlag $indexName = true): this {
        $this->spatialIndex = $indexName;
        return $this;
    }

    public function vectorIndex(IndexFlag $indexName = true): this {
        $this->vectorIndex = $indexName;
        return $this;
    }

    public function storedAs(SqlValue $expression): this {
        $this->storedAs = $expression;
        return $this;
    }

    public function virtualAs(SqlValue $expression): this {
        $this->virtualAs = $expression;
        return $this;
    }

    public function type(string $type): this {
        $this->type = $type;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function unique(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        IndexFlag $indexName = true,
    ): this {
        $this->unique = $indexName;
        return $this;
    }

    public function unsigned(bool $value = true): this {
        $this->unsigned = $value;
        return $this;
    }

    public function useCurrent(): this {
        $this->useCurrent = true;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function useCurrentOnUpdate(): this {
        $this->useCurrentOnUpdate = true;
        return $this;
    }

    // The ON UPDATE expression the MySQL grammar writes.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function onUpdate(SqlValue $expression): this {
        $this->onUpdate = $expression;
        return $this;
    }
}
