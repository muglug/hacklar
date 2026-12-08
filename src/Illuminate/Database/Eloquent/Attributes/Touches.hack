namespace Illuminate\Database\Eloquent\Attributes;

use namespace HH\Lib\Vec;

final class Touches implements \HH\ClassAttribute {
    public vec<string> $relations;

    public function __construct(
        AppendSelection $relations,
        string ...$more
    )[write_props] {
        $this->relations = $relations is string
            ? Vec\concat(vec[$relations], $more)
            : $relations;
    }
}
