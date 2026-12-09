namespace HackCompat\Queue;

use namespace HH\Lib\{C, Regex};
use type Illuminate\Queue\InvalidPayloadException;

/**
 * Validates the typed JSON of a queued job while a generated codec
 * (bin/job-codecs) rebuilds it. Each check takes the value and its path
 * in the job's data, and throws InvalidPayloadException naming the path
 * and the expected type on a mismatch. Models are restored through the
 * connection the decoder carries.
 */
final class JobDecoder {
    public function __construct(public \Hacklar\Executor $db) {}

    public function invalid(string $path, string $expected): noreturn {
        throw new InvalidPayloadException(
            'Invalid queued job data at '.$path.': expected '.$expected,
        );
    }

    // A JSON object's fields: the data of a job, value object or shape.
    public function fields(mixed $value, string $path): dict<string, mixed> {
        if ($value is vec<_> && C\is_empty($value)) return dict[];
        if (!($value is dict<_, _>)) $this->invalid($path, 'an object');
        $fields = dict[];
        foreach ($value as $key => $field)
            $fields[(string)$key] = $field;
        return $fields;
    }

    // A required field.
    public function field(
        dict<string, mixed> $fields,
        string $key,
        string $path,
    ): mixed {
        if (!C\contains_key($fields, $key)) $this->invalid($path, 'a value');
        return $fields[$key];
    }

    public function intValue(mixed $value, string $path): int {
        if ($value is int) return $value;
        $this->invalid($path, 'an int');
    }

    public function stringValue(mixed $value, string $path): string {
        if ($value is string) return $value;
        $this->invalid($path, 'a string');
    }

    // A float; JSON writes whole floats without a fraction when a payload
    // is re-encoded, so ints are accepted.
    public function floatValue(mixed $value, string $path): float {
        if ($value is float) return $value;
        if ($value is int) return (float)$value;
        $this->invalid($path, 'a float');
    }

    public function boolValue(mixed $value, string $path): bool {
        if ($value is bool) return $value;
        $this->invalid($path, 'a bool');
    }

    public function numValue(mixed $value, string $path): num {
        if ($value is num) return $value;
        $this->invalid($path, 'a number');
    }

    public function arraykeyValue(mixed $value, string $path): arraykey {
        if ($value is arraykey) return $value;
        $this->invalid($path, 'an int or a string');
    }

    // An int key of a dict or keyset; JSON object keys are strings.
    public function intKey(mixed $key, string $path): int {
        if ($key is int) return $key;
        if ($key is string && Regex\matches($key, re'/^-?(0|[1-9][0-9]*)$/D'))
            return (int)$key;
        $this->invalid($path, 'an int key');
    }

    // A string key of a dict or keyset; numeric JSON object keys may come
    // back as ints.
    public function stringKey(mixed $key, string $path): string {
        if ($key is string) return $key;
        if ($key is int) return (string)$key;
        $this->invalid($path, 'a string key');
    }

    // An enum value or key: the result of the enum's coerce().
    public function enumValue<T>(?T $value, string $path, string $expected): T {
        if ($value is null) $this->invalid($path, $expected);
        return $value;
    }

    public function vecOf<T>(
        mixed $value,
        string $path,
        (function(mixed): T) $item,
    ): vec<T> {
        if (!($value is vec<_>)) $this->invalid($path, 'a list');
        $items = vec[];
        foreach ($value as $element)
            $items[] = $item($element);
        return $items;
    }

    // A list whose items restore models; they load one after another on
    // the decoder's connection.
    public async function vecOfAsync<T>(
        mixed $value,
        string $path,
        (function(mixed): Awaitable<T>) $item,
    ): Awaitable<vec<T>> {
        if (!($value is vec<_>)) $this->invalid($path, 'a list');
        $items = vec[];
        foreach ($value as $element)
            $items[] = await $item($element);
        return $items;
    }

    public function dictOf<Tk as arraykey, Tv>(
        mixed $value,
        string $path,
        (function(arraykey): Tk) $key,
        (function(mixed): Tv) $item,
    ): dict<Tk, Tv> {
        $items = dict[];
        foreach ($this->entries($value, $path) as $k => $element)
            $items[$key($k)] = $item($element);
        return $items;
    }

    public async function dictOfAsync<Tk as arraykey, Tv>(
        mixed $value,
        string $path,
        (function(arraykey): Tk) $key,
        (function(mixed): Awaitable<Tv>) $item,
    ): Awaitable<dict<Tk, Tv>> {
        $items = dict[];
        foreach ($this->entries($value, $path) as $k => $element)
            $items[$key($k)] = await $item($element);
        return $items;
    }

    public function keysetOf<Tk as arraykey>(
        mixed $value,
        string $path,
        (function(mixed): Tk) $item,
    ): keyset<Tk> {
        if (!($value is vec<_>)) $this->invalid($path, 'a list');
        $items = keyset[];
        foreach ($value as $element)
            $items[] = $item($element);
        return $items;
    }

    public function nullableOf<T>(
        mixed $value,
        (function(mixed): T) $item,
    ): ?T {
        return $value is null ? null : $item($value);
    }

    public async function nullableOfAsync<T>(
        mixed $value,
        (function(mixed): Awaitable<T>) $item,
    ): Awaitable<?T> {
        if ($value is null) return null;
        return await $item($value);
    }

    // The items of a tuple, stored as a list of its length.
    public function tupleOf(
        mixed $value,
        int $count,
        string $path,
    ): vec<mixed> {
        if (!($value is vec<_>) || C\count($value) !== $count)
            $this->invalid($path, 'a list of '.$count.' items');
        return $value;
    }

    private function entries(
        mixed $value,
        string $path,
    ): dict<arraykey, mixed> {
        if ($value is vec<_> && C\is_empty($value)) return dict[];
        if (!($value is dict<_, _>)) $this->invalid($path, 'an object');
        return $value;
    }
}
