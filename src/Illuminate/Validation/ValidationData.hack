namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\Arr;

// Laravel's Illuminate\Validation\ValidationData: gathers the flattened
// data a wildcard attribute such as "users.*.name" can match.
final abstract class ValidationData {
    // Initialize and gather data for the given attribute.
    public static function initializeAndGatherData(
        string $attribute,
        KeyedContainer<arraykey, mixed> $masterData,
    ): dict<arraykey, mixed> {
        $data =
            Arr::dot(self::initializeAttributeOnData($attribute, $masterData));

        foreach (
            self::extractValuesForWildcards($masterData, $data, $attribute) as
                $key => $value
        ) {
            $data[$key] = $value;
        }
        return $data;
    }

    // Gather a copy of the attribute data filled with any missing
    // attributes.
    protected static function initializeAttributeOnData(
        string $attribute,
        KeyedContainer<arraykey, mixed> $masterData,
    ): dict<arraykey, mixed> {
        $explicitPath = self::getLeadingExplicitAttributePath($attribute);

        $data = self::extractDataFromPath($explicitPath, $masterData);

        if (!Str\contains($attribute, '*') || Str\ends_with($attribute, '*'))
            return $data;

        $target = $data;
        self::dataSet(inout $target, Str\split($attribute, '.'), null);
        return $target is KeyedContainer<_, _> ? dict($target) : dict[];
    }

    // Get all of the exact attribute values for a given wildcard attribute.
    protected static function extractValuesForWildcards(
        KeyedContainer<arraykey, mixed> $masterData,
        KeyedContainer<arraykey, mixed> $data,
        string $attribute,
    ): dict<arraykey, mixed> {
        $pattern = Str\replace(
            \preg_quote($attribute, '/') as string,
            '\\*',
            '[^\\.]*',
        );
        $regex = '/^'.$pattern.'/';

        // The pattern has no groups, and its wildcards match one segment
        // each, so the match is the key's first segments.
        $segments = C\count(Str\split($attribute, '.'));
        $keys = keyset[];
        foreach ($data as $key => $_) {
            /* HAKANA_IGNORE[NonLiteralRegex] Laravel's wildcard pattern. */
            if (\preg_match($regex, (string)$key) === 1)
                $keys[] = Str\join(
                    Vec\take(Str\split((string)$key, '.'), $segments),
                    '.',
                );
        }

        $data = dict[];
        foreach ($keys as $key) {
            $data[$key] = Arr::get($masterData, $key);
        }
        return $data;
    }

    // Extract data based on the given dot-notated path.
    public static function extractDataFromPath(
        ?string $attribute,
        KeyedContainer<arraykey, mixed> $masterData,
    ): dict<arraykey, mixed> {
        $results = dict[];

        if ($attribute is null) return dict($masterData);
        if (!Arr::has($masterData, $attribute)) return $results;

        /* HAKANA_IGNORE[UnusedReturnValue] set() updates $results. */
        Arr::set(inout $results, $attribute, Arr::get($masterData, $attribute));

        return $results;
    }

    // Get the explicit part of the attribute name, such as "foo.bar" for
    // "foo.bar.*.baz", or null when the attribute starts with a wildcard.
    public static function getLeadingExplicitAttributePath(
        string $attribute,
    ): ?string {
        $path = Str\trim_right(Str\split($attribute, '*')[0], '.');
        return $path === '' ? null : $path;
    }

    // Laravel's data_set($target, $key, $value, true), which fills each
    // wildcard match.
    private static function dataSet(
        inout mixed $target,
        vec<string> $segments,
        mixed $value,
    ): void {
        $segment = $segments[0];
        $rest = Vec\drop($segments, 1);
        if ($segment === '*') {
            $items = $target is KeyedContainer<_, _> ? dict($target) : dict[];
            foreach ($items as $key => $inner) {
                if (C\is_empty($rest)) {
                    $items[$key] = $value;
                } else {
                    self::dataSet(inout $inner, $rest, $value);
                    $items[$key] = $inner;
                }
            }
            $target = $items;
            return;
        }

        $items = $target is KeyedContainer<_, _> ? dict($target) : dict[];
        $key = \Hacklar\DataPath::key($items, $segment);
        if (C\is_empty($rest)) {
            $items[$key] = $value;
        } else {
            $inner = $items[$key] ?? dict[];
            self::dataSet(inout $inner, $rest, $value);
            $items[$key] = $inner;
        }
        $target = $items;
    }
}
