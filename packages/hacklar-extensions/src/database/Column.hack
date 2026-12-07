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
    public function read(\HackCompat\RawRow $row): T {
        invariant(
            C\contains_key($row, $this->field),
            'Missing database field %s',
            $this->field,
        );
        return ($this->decode)($row[$this->field]);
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
