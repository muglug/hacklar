namespace Hacklar;

use namespace HH\Lib\C;
// Invariance ties the value parameter of a predicate to this exact column.
final class Column<T> extends \Hacklar\NamedColumn {
    public function __construct(
        private string $field,
        private (function(mixed): T) $decode,
        private ?(function(T): \HackCompat\Scalar) $encode = null,
    )[write_props] {}
    public function name(): string {
        return $this->field;
    }
    // An attribute the row does not have reads as null, as Laravel's
    // getAttribute returns null for an unset attribute, when the column's
    // type admits null. A non-nullable column has no value to give, so it
    // still fails.
    public function read(\HackCompat\RawRow $row): T {
        if (C\contains_key($row, $this->field))
            return ($this->decode)($row[$this->field]);
        try {
            return ($this->decode)(null);
        } catch (\Exception $_) {
            invariant_violation('Missing database field %s', $this->field);
        }
    }
    public function write(T $value): \HackCompat\Scalar {
        $encode = $this->encode;
        return
            $encode is null ? \Hacklar\Value::scalar($value) : $encode($value);
    }

    public function hasCustomEncoder()[]: bool {
        return $this->encode is nonnull;
    }
}
