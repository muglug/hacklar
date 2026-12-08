namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};

// Laravel's Illuminate\Validation\Rules\StringRule, made by Rule::string().
final class StringRule implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The constraints for the string rule.
    protected vec<string> $constraints = vec['string'];

    // The field under validation must be entirely Unicode alphabetic
    // characters.
    public function alpha(bool $ascii = false): this {
        return $this->addRule($ascii ? 'alpha:ascii' : 'alpha');
    }

    // The field may have alpha-numeric characters, dashes and underscores.
    public function alphaDash(bool $ascii = false): this {
        return $this->addRule($ascii ? 'alpha_dash:ascii' : 'alpha_dash');
    }

    // The field must be entirely Unicode alpha-numeric characters.
    public function alphaNumeric(bool $ascii = false): this {
        return $this->addRule($ascii ? 'alpha_num:ascii' : 'alpha_num');
    }

    // The field must be entirely 7-bit ASCII characters.
    public function ascii(): this {
        return $this->addRule('ascii');
    }

    // The field must have a length between the given min and max.
    public function between(int $min, int $max): this {
        return $this->addRule('between:'.(string)$min.','.(string)$max);
    }

    // The field must not end with one of the given values.
    public function doesntEndWith(string ...$values): this {
        return $this->addRule('doesnt_end_with:'.Str\join($values, ','));
    }

    // The field must not start with one of the given values.
    public function doesntStartWith(string ...$values): this {
        return $this->addRule('doesnt_start_with:'.Str\join($values, ','));
    }

    // The field must end with one of the given values.
    public function endsWith(string ...$values): this {
        return $this->addRule('ends_with:'.Str\join($values, ','));
    }

    // The field must have the exact length.
    public function exactly(int $value): this {
        return $this->addRule('size:'.(string)$value);
    }

    // The field must be lowercase.
    public function lowercase(): this {
        return $this->addRule('lowercase');
    }

    // The field must not be longer than the given length.
    public function max(int $value): this {
        return $this->addRule('max:'.(string)$value);
    }

    // The field must be at least the given length.
    public function min(int $value): this {
        return $this->addRule('min:'.(string)$value);
    }

    // The field must start with one of the given values.
    public function startsWith(string ...$values): this {
        return $this->addRule('starts_with:'.Str\join($values, ','));
    }

    // The field must be uppercase.
    public function uppercase(): this {
        return $this->addRule('uppercase');
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return Str\join(Vec\unique($this->constraints), '|');
    }

    // Add custom rules to the validation rules array.
    protected function addRule(\HackCompat\Validation\RuleFields $rules): this {
        $this->constraints = Vec\concat(
            $this->constraints,
            $rules is string ? vec[$rules] : vec($rules),
        );

        return $this;
    }
}
