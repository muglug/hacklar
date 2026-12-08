namespace Illuminate\Database\Schema;

use type HackCompat\Database\{ColumnDefault, IndexFlag, SqlValue};
use type Illuminate\Contracts\Database\Query\Expression;

/**
 * Laravel's column definition. Laravel's is a Fluent whose modifiers are
 * magic calls; here each attribute is a typed property and each modifier an
 * explicit method. Generated column, raw column and raw default SQL must be
 * an Expression (a checked \Hacklar\Sql), since raw SQL is never built from
 * runtime strings. The PostgreSQL and SQL Server modifiers (always,
 * generatedAs, persisted, using) are not ported.
 */
<<__Sealed(ForeignIdColumnDefinition::class)>>
class ColumnDefinition {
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

    public function __construct(public string $type, public string $name) {}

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
