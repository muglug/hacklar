namespace HackCompat\Testing;

use namespace HH\Lib\{C, Str};

// PHPUnit's LogicalNot: matches what the wrapped constraint does not, and
// negates its description.
final class LogicalNot extends Constraint {
    public function __construct(private Constraint $constraint) {}

    <<__Override>>
    protected function matches(mixed $other): bool {
        return !($this->constraint->evaluate($other, '', true) ?? false);
    }

    <<__Override>>
    public function toString(): string {
        return self::negate($this->constraint->toString());
    }

    <<__Override>>
    protected function failureDescription(mixed $other): string {
        return self::negate($this->constraint->failureDescription($other));
    }

    // PHPUnit's negation of a description's verbs, in its first line.
    public static function negate(string $string): string {
        $lines = Str\split($string, "\n", 2);
        $first = Str\replace_every($lines[0], dict[
            'contains ' => 'does not contain ',
            'exists' => 'does not exist',
            'has ' => 'does not have ',
            'is ' => 'is not ',
            'are ' => 'are not ',
            'matches ' => 'does not match ',
            'starts with ' => 'starts not with ',
            'ends with ' => 'ends not with ',
            'reference ' => 'don\'t reference ',
        ]);
        return C\count($lines) > 1 ? $first."\n".$lines[1] : $first;
    }
}
