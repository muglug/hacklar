namespace HackCompat\Uri;

use namespace HH\Lib\{C, Str, Vec};

/**
 * League\Uri\QueryString::extract: a query string read into nested
 * arrays as PHP's parse_str does ("a[b][]=c" nests, "a[]" appends), but
 * with names kept as they are, where parse_str turns "." and " " into
 * "_". Pairs are split on "&", names and values are rawurldecoded ("+"
 * stays "+", as in RFC 3986), and a pair without "=" has the value "".
 * Int-like names become int keys, as they would in a PHP array, and
 * nested lists (keys 0..n-1) are vecs.
 */
abstract final class QueryString {
    public static function extract(string $query): dict<arraykey, mixed> {
        $data = dict[];
        if ($query === '') return $data;
        foreach (Str\split($query, '&') as $pair) {
            if ($pair === '') continue;
            $equals = Str\search($pair, '=');
            $name = \rawurldecode(
                $equals is null ? $pair : Str\slice($pair, 0, $equals),
            );
            $value = $equals is null
                ? ''
                : \rawurldecode(Str\slice($pair, $equals + 1));
            $data = self::extractVariable($data, $name, $value);
        }
        return self::lists($data);
    }

    // Nested arrays whose keys run 0..n-1, which PHP calls lists, as vecs.
    private static function lists(
        dict<arraykey, mixed> $data,
    ): dict<arraykey, mixed> {
        foreach ($data as $key => $value) {
            if ($value is dict<_, _>) {
                $value = self::lists($value);
                $data[$key] = C\is_empty($value) ||
                    Vec\keys($value) === Vec\range(0, C\count($value) - 1)
                    ? vec($value)
                    : $value;
            }
        }
        return $data;
    }

    // Set the value at the PHP variable name, whose "[...]" segments name
    // nested keys, as League's extractPhpVariable does.
    private static function extractVariable(
        dict<arraykey, mixed> $data,
        string $name,
        string $value,
    ): dict<arraykey, mixed> {
        if ($name === '') return $data;
        $left = Str\search($name, '[');
        $right = $left is null ? null : Str\search($name, ']', $left);
        if ($left is null || $right is null) {
            $data[self::key($name)] = $value;
            return $data;
        }
        $base = Str\slice($name, 0, $left);
        if ($base === '') return $data;
        $key = self::key($base);
        $child = $data[$key] ?? null;
        $child = $child is dict<_, _> ? $child : dict[];
        $remaining = Str\slice($name, $right + 1);
        if (!Str\starts_with($remaining, '[') || !Str\contains($remaining, ']'))
            $remaining = '';
        $inner = Str\slice($name, $left + 1, $right - $left - 1);
        if ($inner === '' && $remaining === '') {
            $child[self::nextIndex($child)] = $value;
        } else if ($inner === '') {
            $index = self::nextIndex($child);
            $grandchild = self::extractVariable(dict[], '0'.$remaining, $value);
            $child[$index] = $grandchild[0] ?? dict[];
        } else {
            $child = self::extractVariable($child, $inner.$remaining, $value);
        }
        $data[$key] = $child;
        return $data;
    }

    // The key PHP would store the name under: an int for an int-like name.
    private static function key(string $name): arraykey {
        $index = (int)$name;
        return (string)$index === $name ? $index : $name;
    }

    // The key PHP's $array[] would append at.
    private static function nextIndex(dict<arraykey, mixed> $data): int {
        $max = null;
        foreach ($data as $key => $_) {
            if ($key is int && ($max is null || $key > $max)) $max = $key;
        }
        return $max is null ? 0 : $max + 1;
    }
}
