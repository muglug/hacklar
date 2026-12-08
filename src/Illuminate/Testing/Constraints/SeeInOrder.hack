namespace Illuminate\Testing\Constraints;

use namespace HH\Lib\Str;

// Laravel's SeeInOrder constraint: the values appear in the content in
// the given order, after decoding HTML entities.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class SeeInOrder extends \HackCompat\Testing\Constraint {
    protected string $failedValue = '';

    public function __construct(protected string $content) {}

    <<__Override>>
    public function matches(mixed $values): bool {
        $decodedContent =
            \html_entity_decode($this->content, \ENT_QUOTES, 'UTF-8');
        $position = 0;
        foreach ($values is Traversable<_> ? $values : vec[] as $value) {
            if ($value is null) continue;
            $value = (string)($value as arraykey);
            if ($value === '' || $value === '0') continue;
            $decodedValue = \html_entity_decode($value, \ENT_QUOTES, 'UTF-8');
            $valuePosition =
                \mb_strpos($decodedContent, $decodedValue, $position);
            if ($valuePosition === false || $valuePosition < $position) {
                $this->failedValue = $value;
                return false;
            }
            $position = (int)$valuePosition + (int)\mb_strlen($decodedValue);
        }
        return true;
    }

    <<__Override>>
    public function failureDescription(mixed $_values): string {
        return Str\format(
            '\'%s\' contains "%s" in specified order.',
            $this->content,
            $this->failedValue,
        );
    }

    <<__Override>>
    public function toString(): string {
        return nameof SeeInOrder;
    }
}
