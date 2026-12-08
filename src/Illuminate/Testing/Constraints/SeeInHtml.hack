namespace Illuminate\Testing\Constraints;

use namespace HH\Lib\{Regex, Str};

/**
 * Laravel's SeeInHtml constraint: the values appear in the content once
 * tags are stripped, entities decoded and whitespace collapsed, in order
 * when $ordered, or none of them when $negate. Whitespace is matched as
 * \s or a Unicode space separator, which PHP's /u gives \s.
 */
final class SeeInHtml extends \HackCompat\Testing\Constraint {
    protected string $failedValue = '';

    public function __construct(
        protected string $content,
        protected bool $ordered = false,
        protected bool $negate = false,
    ) {}

    <<__Override>>
    public function matches(mixed $values): bool {
        $normalizedContent = $this->normalize($this->content);
        $position = 0;
        foreach ($values is Traversable<_> ? $values : vec[] as $value) {
            if ($value is null) continue;
            $value = (string)($value as arraykey);
            if (Str\trim($value) === '') continue;
            $normalizedValue = $this->normalize($value);
            $valuePosition =
                \mb_strpos($normalizedContent, $normalizedValue, $position);
            if ($this->negate) {
                if ($valuePosition !== false) {
                    $this->failedValue = $value;
                    return false;
                }
                continue;
            }
            if ($valuePosition === false || $valuePosition < $position) {
                $this->failedValue = $value;
                return false;
            }
            if ($this->ordered)
                $position =
                    (int)$valuePosition + (int)\mb_strlen($normalizedValue);
        }
        return true;
    }

    <<__Override>>
    public function failureDescription(mixed $_values): string {
        if ($this->negate)
            return Str\format(
                '\'%s\' does not contain "%s".',
                $this->content,
                $this->failedValue,
            );
        return Str\format(
            '\'%s\' contains "%s"%s',
            $this->content,
            $this->failedValue,
            $this->ordered ? ' in specified order.' : '.',
        );
    }

    protected function normalize(string $value): string {
        $value = \strip_tags($value);
        $value = \html_entity_decode($value, \ENT_QUOTES, 'UTF-8');
        $value = Str\trim($value);
        return Regex\replace($value, re'/[\s\p{Zs}]+/u', ' ');
    }

    <<__Override>>
    public function toString(): string {
        return nameof SeeInHtml;
    }
}
