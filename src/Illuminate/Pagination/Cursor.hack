namespace Illuminate\Pagination;

use namespace HH\Lib\{C, Str, Vec};

case type CursorValue = \HackCompat\Scalar | bool;
case type CursorPosition = Cursor | string;

final class Cursor {
    const string DIRECTION = '_pointsToNextItems';

    public function __construct(
        private dict<string, \HackCompat\Scalar> $parameters,
        private bool $pointsToNextItems = true,
    ) {}

    public function parameter(string $parameterName): \HackCompat\Scalar {
        if (!C\contains_key($this->parameters, $parameterName)) {
            throw new \UnexpectedValueException(
                'Unable to find parameter ['.
                $parameterName.
                '] in pagination item.',
            );
        }
        return $this->parameters[$parameterName];
    }

    public function parameters(
        vec<string> $parameterNames,
    ): vec<\HackCompat\Scalar> {
        return Vec\map($parameterNames, $name ==> $this->parameter($name));
    }

    public function pointsToNextItems(): bool {
        return $this->pointsToNextItems;
    }
    public function pointsToPreviousItems(): bool {
        return !$this->pointsToNextItems();
    }

    public function toArray(): dict<string, CursorValue> {
        $values = dict($this->parameters);
        $values[self::DIRECTION] = $this->pointsToNextItems();
        return $values;
    }

    public function encode(): string {
        $json = \json_encode($this->toArray());
        invariant($json is string, 'Cannot encode cursor');
        return Str\trim_right(
            Str\replace(Str\replace(\base64_encode($json), '+', '-'), '/', '_'),
            '=',
        );
    }

    public static function fromEncoded(?string $encodedString): ?Cursor {
        if ($encodedString is null) return null;
        $bytes = \base64_decode(
            Str\replace(Str\replace($encodedString, '-', '+'), '_', '/'),
            true,
        );
        if (!($bytes is string)) return null;
        $payload = self::decodePayload($bytes);
        if (!($payload is dict<_, _>)) return null;
        $direction = $payload[self::DIRECTION] ?? null;
        if (!($direction is bool)) return null;
        unset($payload[self::DIRECTION]);
        $parameters = dict[];
        foreach ($payload as $key => $value) {
            if (
                !($key is string) ||
                !($value is arraykey || $value is float || $value is null)
            ) return null;
            $parameters[$key] = $value;
        }
        return new Cursor($parameters, $direction);
    }
    private static function decodePayload(string $bytes): mixed {
        return \json_decode($bytes, true, 512, \JSON_FB_HACK_ARRAYS);
    }
}
