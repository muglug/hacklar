namespace Illuminate\Validation\Rules;

use namespace HH\Lib\Str;

// Laravel's Illuminate\Validation\Rules\Exists. The Validator runs the
// exists rule asynchronously through Validator::validateExists(); this
// class builds the rule and its string.
final class Exists implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable, DatabaseRule;

    // Convert the rule to a validation string.
    public function __toString(): string {
        return Str\trim_right(
            Str\format(
                'exists:%s,%s,%s',
                $this->table,
                $this->column,
                $this->formatWheres(),
            ),
            ',',
        );
    }
}
