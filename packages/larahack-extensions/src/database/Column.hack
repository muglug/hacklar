namespace Lara;

use namespace HH\Lib\C;
// Invariance ties the value parameter of a predicate to this exact column.
final class Column<T> extends \Lara\NamedColumn {
  public function __construct(
    private string $field,
    private (function(mixed): T) $decode,
  )[write_props] {}
  public function name(): string {
    return $this->field;
  }
  public function read(\Lara\RawRow $row): T {
    invariant(
      C\contains_key($row, $this->field),
      'Missing database field %s',
      $this->field,
    );
    return ($this->decode)($row[$this->field]);
  }
}
