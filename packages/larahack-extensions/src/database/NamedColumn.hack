namespace Lara;
abstract class NamedColumn {
  abstract public function name(): string;
  abstract public function readUntyped(\Lara\RawRow $row): mixed;
}
