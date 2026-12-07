namespace Illuminate\Database\Eloquent\Attributes;

use namespace HH\Lib\Vec;

case type AppendSelection = string | vec<string>;

final class Appends implements \HH\ClassAttribute {
    public vec<string> $columns;

    public function __construct(
        AppendSelection $columns,
        string ...$more
    )[write_props] {
        $this->columns =
            $columns is string ? Vec\concat(vec[$columns], $more) : $columns;
    }
}
