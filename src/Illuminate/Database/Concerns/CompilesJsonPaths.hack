namespace Illuminate\Database\Concerns;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Hacklar\Sql;

/**
 * Laravel's CompilesJsonPaths: splits a "column->path->to" selector into
 * the wrapped column and a JSON path. The path is a bound string literal
 * ('$."path"."to"'), as raw SQL is built only from literals.
 */
trait CompilesJsonPaths {
    require extends \Illuminate\Database\Grammar;

    protected function wrapJsonFieldAndPath(string $column): (Sql, Sql) {
        $parts = Str\split($column, '->', 2);
        $field = $this->wrap($parts[0]);
        $path = C\count($parts) > 1
            ? $this->wrapJsonPath($parts[1], '->')
            : Sql::literal('$');
        return tuple($field, $path);
    }

    protected function wrapJsonPath(
        string $value,
        string $delimiter = '->',
    ): Sql {
        $value = Regex\replace($value, re"/([\\\\]+)?\\'/", "''");
        $segments = Vec\map(
            Str\split($value, $delimiter),
            $segment ==> $this->wrapJsonPathSegment($segment),
        );
        $path = Str\join($segments, '.');
        return
            Sql::literal('$'.(Str\starts_with($path, '[') ? $path : '.'.$path));
    }

    protected function wrapJsonPathSegment(string $segment): string {
        $parts = Regex\first_match($segment, re'/(\[[^\]]+\])+$/');
        if ($parts is nonnull) {
            $key = Str\strip_suffix($segment, $parts[0]);
            if ($key !== '') return '"'.$key.'"'.$parts[0];
            return $parts[0];
        }
        return '"'.$segment.'"';
    }
}
