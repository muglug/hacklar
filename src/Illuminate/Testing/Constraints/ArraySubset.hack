namespace Illuminate\Testing\Constraints;

use namespace HH\Lib\{C, Dict};

/**
 * Laravel's ArraySubset constraint: $other with the subset written over
 * it, recursively (PHP's array_replace_recursive), must still equal
 * $other, loosely or, when strict, identically. Hack's vec and dict never
 * compare equal, so both sides are compared as dicts.
 */
final class ArraySubset extends \HackCompat\Testing\Constraint {
    public function __construct(
        protected KeyedContainer<arraykey, mixed> $subset,
        protected bool $strict = false,
    ) {}

    <<__Override>>
    public function evaluate(
        mixed $other,
        string $description = '',
        bool $returnResult = false,
    ): ?bool {
        $other = self::toDict($other);
        $patched = self::replaceRecursive($other, self::toDict($this->subset));
        $result = $this->strict
            ? $other === $patched
            : \HH\Lib\Legacy_FIXME\eq($other, $patched);
        if ($returnResult) return $result;
        if (!$result) $this->fail($other, $description);
        return null;
    }

    <<__Override>>
    protected function matches(mixed $other): bool {
        return $this->evaluate($other, '', true) ?? false;
    }

    <<__Override>>
    public function toString(): string {
        return
            'has the subset '.\HackCompat\Testing\Assert::export($this->subset);
    }

    <<__Override>>
    protected function failureDescription(mixed $_other): string {
        return 'an array '.$this->toString();
    }

    private static function toDict(mixed $value): mixed {
        if (!($value is KeyedContainer<_, _>)) return $value;
        return Dict\map($value, $v ==> self::toDict($v));
    }

    private static function replaceRecursive(
        mixed $base,
        mixed $replacement,
    ): mixed {
        if (!($base is KeyedContainer<_, _>)) return $replacement;
        if (!($replacement is KeyedContainer<_, _>)) return $replacement;
        $result = dict($base);
        foreach ($replacement as $key => $value) {
            $result[$key] = C\contains_key($result, $key) &&
                $result[$key] is KeyedContainer<_, _> &&
                $value is KeyedContainer<_, _>
                ? self::replaceRecursive($result[$key], $value)
                : $value;
        }
        return $result;
    }
}
