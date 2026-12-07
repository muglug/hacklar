namespace Illuminate\Config;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Config\ConfigKeys;

/**
 * Configuration items addressed by dot notation, as Laravel's Arr::get,
 * has and set read them: a key that exists as written wins, otherwise each
 * dot-separated segment descends one level. Numeric string keys are
 * integer keys, as in PHP arrays. Laravel's Macroable is left out, as it
 * relies on __call.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's repository is extensible. */
class Repository implements \Illuminate\Contracts\Config\Repository {
    public function __construct(
        protected dict<arraykey, mixed> $items = dict[],
    ) {}

    public function has(ConfigKeys $key): bool {
        $keys = $key is arraykey
            ? vec[$key]
            : Vec\map(vec($key), $one ==> $one as arraykey);
        if (C\is_empty($this->items) || C\is_empty($keys)) return false;
        foreach ($keys as $one)
            if (!self::lookup($this->items, $one) is nonnull) return false;
        return true;
    }

    public function get(ConfigKeys $key, mixed $default = null): mixed {
        if (!($key is arraykey)) return $this->getMany($key);
        $found = self::lookup($this->items, $key);
        return $found is null ? $default : $found['value'];
    }

    // Keys with defaults; a key listed without one (under a numeric key)
    // defaults to null.
    public function getMany(
        KeyedContainer<arraykey, mixed> $keys,
    ): dict<arraykey, mixed> {
        $config = dict[];
        foreach ($keys as $key => $default) {
            if ($key is int || \is_numeric($key)) {
                $key = $default as arraykey;
                $default = null;
            }
            $found = self::lookup($this->items, $key);
            $config[$key] = $found is null ? $default : $found['value'];
        }
        return $config;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's typed getters take a default. */
    public function string(arraykey $key, mixed $default = null): string {
        $value = $this->get($key, $default);
        if ($value is string) return $value;
        throw self::typeError($key, 'a string', $value);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's typed getters take a default. */
    public function integer(arraykey $key, mixed $default = null): int {
        $value = $this->get($key, $default);
        if ($value is int) return $value;
        throw self::typeError($key, 'an integer', $value);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's typed getters take a default. */
    public function float(arraykey $key, mixed $default = null): float {
        $value = $this->get($key, $default);
        if ($value is float) return $value;
        throw self::typeError($key, 'a float', $value);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's typed getters take a default. */
    public function boolean(arraykey $key, mixed $default = null): bool {
        $value = $this->get($key, $default);
        if ($value is bool) return $value;
        throw self::typeError($key, 'a boolean', $value);
    }

    public function array(
        arraykey $key,
        mixed $default = null,
    ): KeyedContainer<arraykey, mixed> {
        $value = $this->get($key, $default);
        if ($value is vec<_>) return $value;
        if ($value is dict<_, _>) return dict($value);
        throw self::typeError($key, 'an array', $value);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's typed getters take a default. */
    public function collection(
        arraykey $key,
        mixed $default = null,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        return new \Illuminate\Support\Collection($this->array($key, $default));
    }

    public function set(ConfigKeys $key, mixed $value = null): void {
        $keys = $key is arraykey ? dict[$key => $value] : $key;
        foreach ($keys as $name => $one) {
            $this->items =
                self::assign($this->items, Str\split((string)$name, '.'), $one);
        }
    }

    public function prepend(arraykey $key, mixed $value): void {
        $array = $this->get($key, vec[]);
        if ($array is vec<_>) {
            $this->set($key, Vec\concat(vec[$value], $array));
            return;
        }
        // Like array_unshift: integer keys are renumbered after the value.
        $array = $array as KeyedContainer<_, _>;
        $result = dict[0 => $value];
        $next = 1;
        foreach ($array as $k => $v) {
            if ($k is int) {
                $result[$next] = $v;
                $next++;
            } else {
                $result[$k] = $v;
            }
        }
        $this->set($key, $result);
    }

    public function push(arraykey $key, mixed $value): void {
        $array = $this->get($key, vec[]);
        if ($array is vec<_>) {
            $array[] = $value;
            $this->set($key, $array);
            return;
        }
        $array = dict($array as dict<_, _>);
        $next = 0;
        foreach ($array as $k => $_) {
            if ($k is int && $k >= $next) $next = $k + 1;
        }
        $array[$next] = $value;
        $this->set($key, $array);
    }

    public function all(): dict<arraykey, mixed> {
        return $this->items;
    }

    public function offsetExists(arraykey $key): bool {
        return $this->has($key);
    }

    public function offsetGet(arraykey $key): mixed {
        return $this->get($key);
    }

    public function offsetSet(arraykey $key, mixed $value): void {
        $this->set($key, $value);
    }

    public function offsetUnset(arraykey $key): void {
        $this->set($key, null);
    }

    // PHP stores numeric string keys as integers.
    private static function normalize(arraykey $key): arraykey {
        if ($key is int) return $key;
        $int = (int)$key;
        return (string)$int === $key ? $int : $key;
    }

    // The value at a dot-notation key, wrapped so a stored null is found.
    private static function lookup(
        dict<arraykey, mixed> $items,
        arraykey $key,
    ): ?shape('value' => mixed) {
        $direct = self::normalize($key);
        if (C\contains_key($items, $direct))
            return shape('value' => $items[$direct]);
        if (!($key is string) || !Str\contains($key, '.')) return null;
        $value = $items;
        foreach (Str\split($key, '.') as $segment) {
            if (!($value is KeyedContainer<_, _>)) return null;
            $segment = self::normalize($segment);
            if (!C\contains_key($value, $segment)) return null;
            $value = $value[$segment];
        }
        return shape('value' => $value);
    }

    private static function assign(
        dict<arraykey, mixed> $items,
        vec<string> $segments,
        mixed $value,
    ): dict<arraykey, mixed> {
        $key = self::normalize($segments[0]);
        if (C\count($segments) === 1) {
            $items[$key] = $value;
            return $items;
        }
        $child = $items[$key] ?? null;
        $child = $child is dict<_, _>
            ? dict($child)
            : ($child is vec<_> ? dict($child) : dict[]);
        $items[$key] = self::assign($child, Vec\drop($segments, 1), $value);
        return $items;
    }

    private static function typeError(
        arraykey $key,
        string $expected,
        mixed $value,
    ): \InvalidArgumentException {
        return new \InvalidArgumentException(Str\format(
            'Configuration value for key [%s] must be %s, %s given.',
            (string)$key,
            $expected,
            \gettype($value) as string,
        ));
    }
}
