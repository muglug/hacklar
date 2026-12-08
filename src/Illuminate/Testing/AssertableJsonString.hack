namespace Illuminate\Testing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Jsonable;
use type Illuminate\Support\Arr;

// An expected JSON value, or a callback that checks the actual one.
case type JsonPathExpectation = null
    | bool
    | int
    | float
    | string
    | KeyedContainer<arraykey, mixed>
    | (function(mixed): bool);

/**
 * Laravel's AssertableJsonString. The JSON is decoded to Hack arrays, so
 * JSON lists are vecs and objects dicts; Hack encodes a dict as a JSON
 * object whatever its keys, so expected lists must be vecs. Hack enums
 * are their values, so enum_value() needs no counterpart. ArrayAccess is
 * the plain offset*() methods, as Hack has no index syntax for objects.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class AssertableJsonString implements \Countable {
    public mixed $json;
    protected mixed $decoded;

    public function __construct(mixed $jsonable) {
        $this->json = $jsonable;
        if ($jsonable is \JsonSerializable) {
            $this->decoded = $jsonable->jsonSerialize();
        } else if ($jsonable is Jsonable) {
            $this->decoded = self::decode($jsonable->toJson());
        } else if ($jsonable is KeyedContainer<_, _>) {
            $this->decoded = $jsonable;
        } else {
            $this->decoded = self::decode((string)($jsonable as ?arraykey));
        }
    }

    private static function decode(string $json): mixed {
        return
            self::phpKeys(\json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS));
    }

    // PHP's json_decode stores decimal integer object keys as integers;
    // HHVM's dicts keep them as strings.
    private static function phpKeys(mixed $value): mixed {
        if ($value is vec<_>) return Vec\map($value, $v ==> self::phpKeys($v));
        if (!($value is dict<_, _>)) return $value;
        $result = dict[];
        foreach ($value as $key => $item) {
            if ($key is string && (string)(int)$key === $key) $key = (int)$key;
            $result[$key] = self::phpKeys($item);
        }
        return $result;
    }

    // Validate and return the decoded response JSON, or the value at the
    // dot path, where * matches every element (Laravel's data_get).
    public function json(?string $key = null): mixed {
        if ($key is null) return $this->decoded;
        return self::dataGet($this->decoded, Str\split($key, '.'));
    }

    private static function dataGet(
        mixed $target,
        vec<string> $segments,
    ): mixed {
        foreach ($segments as $i => $segment) {
            if ($segment === '*') {
                if (!($target is KeyedContainer<_, _>)) return null;
                $rest = Vec\drop($segments, $i + 1);
                $result = vec[];
                foreach ($target as $item)
                    $result[] = self::dataGet($item, $rest);
                return C\contains($rest, '*')
                    ? vec(Arr::collapse($result))
                    : $result;
            }
            if (!($target is KeyedContainer<_, _>)) return null;
            if (C\contains_key($target, $segment)) {
                $target = $target[$segment];
                continue;
            }
            $index = Str\to_int($segment);
            if ($index is null || !C\contains_key($target, $index)) return null;
            $target = $target[$index];
        }
        return $target;
    }

    // Assert that the response JSON has the expected count of items at
    // the given key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertCount(int $count, ?string $key = null): this {
        Assert::assertCount(
            $count,
            $key is null ? $this->decoded : $this->json($key),
            'Failed to assert that the response count matched the expected '.
            (string)$count,
        );
        return $this;
    }

    // Assert that the response has the exact given JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertExact(KeyedContainer<arraykey, mixed> $data): this {
        $actual = $this->reorderAssocKeys(self::container($this->decoded));
        $expected = $this->reorderAssocKeys($data);
        Assert::assertEquals(
            \json_encode(
                $expected,
                \JSON_PRETTY_PRINT | \JSON_UNESCAPED_SLASHES,
            ),
            \json_encode($actual, \JSON_PRETTY_PRINT | \JSON_UNESCAPED_SLASHES),
        );
        return $this;
    }

    // Assert that the response has the similar JSON as given.
    public function assertSimilar(KeyedContainer<arraykey, mixed> $data): this {
        $actual = self::sortedJson(self::container($this->decoded));
        Assert::assertEquals(self::sortedJson($data), $actual);
        return $this;
    }

    // Assert that the response contains the given JSON fragment.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertFragment(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $actual = self::sortedJson(self::container($this->decoded));
        foreach (Arr::sortRecursive($data) as $key => $value) {
            $expected = $this->jsonSearchStrings($key, $value);
            Assert::assertTrue(
                C\any($expected, $needle ==> Str\contains($actual, $needle)),
                "Unable to find JSON fragment: \n\n[".
                self::fragment($key, $value).
                "]\n\nwithin\n\n[".
                $actual.
                '].',
            );
        }
        return $this;
    }

    // Assert that the response does not contain the given JSON fragment.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertMissing(
        KeyedContainer<arraykey, mixed> $data,
        bool $exact = false,
    ): this {
        if ($exact) return $this->assertMissingExact($data);
        $actual = self::sortedJson(self::container($this->decoded));
        foreach (Arr::sortRecursive($data) as $key => $value) {
            $unexpected = $this->jsonSearchStrings($key, $value);
            Assert::assertFalse(
                C\any($unexpected, $needle ==> Str\contains($actual, $needle)),
                "Found unexpected JSON fragment: \n\n[".
                self::fragment($key, $value).
                "]\n\nwithin\n\n[".
                $actual.
                '].',
            );
        }
        return $this;
    }

    // Assert that the response does not contain the exact JSON fragment.
    public function assertMissingExact(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $actual = self::sortedJson(self::container($this->decoded));
        foreach (Arr::sortRecursive($data) as $key => $value) {
            $unexpected = $this->jsonSearchStrings($key, $value);
            if (!C\any($unexpected, $needle ==> Str\contains($actual, $needle)))
                return $this;
        }
        Assert::fail(
            "Found unexpected JSON fragment: \n\n[".
            (string)\json_encode($data, \JSON_UNESCAPED_UNICODE).
            "]\n\nwithin\n\n[".
            $actual.
            '].',
        );
    }

    // Assert that the response does not contain the given path; * matches
    // any one segment.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertMissingPath(string $path): this {
        if (!Str\contains($path, '*')) {
            Assert::assertFalse(Arr::has($this->json(), $path));
            return $this;
        }
        $pattern = '#^'.
            Str\join(
                Vec\map(
                    Str\split($path, '.'),
                    $segment ==> $segment === '*'
                        ? '[^.]+'
                        : \preg_quote($segment, '#') as string,
                ),
                '\.',
            ).
            '(\.|$)#';
        $json = $this->json();
        $keys =
            $json is KeyedContainer<_, _> ? Vec\keys(Arr::dot($json)) : vec[];
        Assert::assertFalse(
            C\any($keys, $key ==> \preg_match($pattern, (string)$key) === 1),
            'Found unexpected path ['.$path.'] within the response JSON.',
        );
        return $this;
    }

    // Assert that the expected value and type exists at the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertPath(
        string $path,
        JsonPathExpectation $expect,
    ): this {
        if (
            $expect is null ||
            $expect is bool ||
            $expect is int ||
            $expect is float ||
            $expect is string ||
            $expect is KeyedContainer<_, _>
        ) {
            Assert::assertSame($expect, $this->json($path));
        } else {
            Assert::assertTrue($expect($this->json($path)));
        }
        return $this;
    }

    // Assert that the given path has the expected values, in any order.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertPathCanonicalizing(
        string $path,
        mixed $expect,
    ): this {
        Assert::assertEqualsCanonicalizing($expect, $this->json($path));
        return $this;
    }

    // Assert that the response has the given structure: list keys name
    // required keys, keyed values nest, and * applies to every element.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertStructure(
        ?KeyedContainer<arraykey, mixed> $structure = null,
        mixed $responseData = null,
        bool $exact = false,
    ): this {
        if ($structure is null)
            return $this->assertSimilar(self::container($this->decoded));
        if ($responseData is nonnull) {
            (new AssertableJsonString($responseData))
                ->assertStructure($structure, null, $exact);
            return $this;
        }
        $decoded = $this->decoded;
        if ($exact) {
            Assert::assertIsArray($decoded);
            $keys = vec[];
            foreach ($structure as $key => $value)
                $keys[] = $value is KeyedContainer<_, _> ? $key : $value;
            if ($keys !== vec['*'])
                Assert::assertEquals(
                    Vec\sort(Vec\map($keys, $k ==> (string)($k as arraykey))),
                    Vec\sort(Vec\map(
                        Vec\keys(self::container($decoded)),
                        $k ==> (string)$k,
                    )),
                );
        }
        foreach ($structure as $key => $value) {
            if ($value is KeyedContainer<_, _> && $key === '*') {
                Assert::assertIsArray($decoded);
                foreach (self::container($decoded) as $responseDataItem)
                    $this->assertStructure($value, $responseDataItem, $exact);
            } else if ($value is KeyedContainer<_, _>) {
                $items = self::container($decoded);
                Assert::assertArrayHasKey($key, $items);
                $this->assertStructure($value, $items[$key], $exact);
            } else {
                Assert::assertArrayHasKey(
                    $value as arraykey,
                    self::container($decoded),
                );
            }
        }
        return $this;
    }

    // Assert that the response is a superset of the given JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSubset(
        KeyedContainer<arraykey, mixed> $data,
        bool $strict = false,
    ): this {
        Assert::assertArraySubset(
            $data,
            $this->decoded,
            $strict,
            $this->assertJsonMessage($data),
        );
        return $this;
    }

    // Reorder associative array keys to make it easy to compare arrays.
    protected function reorderAssocKeys(
        KeyedContainer<arraykey, mixed> $data,
    ): dict<arraykey, mixed> {
        $dotted = Dict\sort_by_key(Arr::dot($data));
        $result = dict[];
        foreach ($dotted as $key => $value)
            Arr::set(inout $result, $key, $value);
        return $result;
    }

    // Get the assertion message for assertJson.
    protected function assertJsonMessage(
        KeyedContainer<arraykey, mixed> $data,
    ): string {
        $flags = \JSON_PRETTY_PRINT |
            \JSON_UNESCAPED_SLASHES |
            \JSON_UNESCAPED_UNICODE;
        $expected = (string)\json_encode($data, $flags);
        $actual = (string)\json_encode($this->decoded, $flags);
        return "Unable to find JSON: \n\n[".
            $expected.
            "]\n\nwithin response JSON:\n\n[".
            $actual.
            "].\n\n";
    }

    // Get the strings to search for a key and value in sorted JSON.
    protected function jsonSearchStrings(
        arraykey $key,
        mixed $value,
    ): vec<string> {
        $needle = Str\slice(self::fragment($key, $value), 1, null);
        $needle = Str\slice($needle, 0, Str\length($needle) - 1);
        return vec[$needle.']', $needle.'}', $needle.','];
    }

    // PHP's json_encode([$key => $value]): a list when the key is 0.
    private static function fragment(arraykey $key, mixed $value): string {
        return (string)\json_encode(
            $key === 0 ? vec[$value] : dict[$key => $value],
            \JSON_UNESCAPED_UNICODE,
        );
    }

    // The JSON of the data sorted recursively; a top-level list stays one.
    private static function sortedJson(
        KeyedContainer<arraykey, mixed> $data,
    ): string {
        $sorted = Arr::sortRecursive($data);
        return (string)\json_encode(
            $data is vec<_> ? vec($sorted) : $sorted,
            \JSON_UNESCAPED_UNICODE,
        );
    }

    // PHP's (array) cast for the decoded value.
    private static function container(
        mixed $value,
    ): KeyedContainer<arraykey, mixed> {
        if ($value is KeyedContainer<_, _>) return $value;
        return $value is null ? vec[] : vec[$value];
    }

    public function count(): int {
        return C\count(self::container($this->decoded));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(arraykey $offset): bool {
        $decoded = $this->decoded;
        return $decoded is KeyedContainer<_, _> &&
            ($decoded[$offset] ?? null) is nonnull;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetGet(arraykey $offset): mixed {
        return self::container($this->decoded)[$offset];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetSet(arraykey $offset, mixed $value): void {
        $decoded = dict(self::container($this->decoded));
        $decoded[$offset] = $value;
        $this->decoded = $decoded;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(arraykey $offset): void {
        $decoded = dict(self::container($this->decoded));
        unset($decoded[$offset]);
        $this->decoded = $decoded;
    }
}
