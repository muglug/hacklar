namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};

// Laravel's Illuminate\Validation\Rules\Numeric, made by Rule::numeric().
final class Numeric implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The constraints for the number rule.
    protected vec<string> $constraints = vec[];

    // Create a new numeric rule instance.
    public function __construct(bool $strict = false) {
        $this->addRule($strict ? 'numeric:strict' : 'numeric');
    }

    // The field under validation must have a size between the given min
    // and max (inclusive).
    public function between(num $min, num $max): Numeric {
        return $this->addRule('between:'.(string)$min.','.(string)$max);
    }

    // The field must contain the specified number of decimal places.
    public function decimal(int $min, ?int $max = null): Numeric {
        $rule = 'decimal:'.(string)$min;

        if ($max is nonnull) $rule .= ','.(string)$max;

        return $this->addRule($rule);
    }

    // The field must have a different value than field.
    public function different(string $field): Numeric {
        return $this->addRule('different:'.$field);
    }

    // The integer under validation must have an exact number of digits.
    public function digits(int $length): Numeric {
        return $this->integer()->addRule('digits:'.(string)$length);
    }

    // The integer under validation must have a length between the given
    // min and max.
    public function digitsBetween(int $min, int $max): Numeric {
        return $this->integer()
            ->addRule('digits_between:'.(string)$min.','.(string)$max);
    }

    // The field must be greater than the given field.
    public function greaterThan(string $field): Numeric {
        return $this->addRule('gt:'.$field);
    }

    // The field must be greater than or equal to the given field.
    public function greaterThanOrEqualTo(string $field): Numeric {
        return $this->addRule('gte:'.$field);
    }

    // The field must be an integer.
    public function integer(bool $strict = false): Numeric {
        return $this->addRule($strict ? 'integer:strict' : 'integer');
    }

    // The field must be less than the given field.
    public function lessThan(string $field): Numeric {
        return $this->addRule('lt:'.$field);
    }

    // The field must be less than or equal to the given field.
    public function lessThanOrEqualTo(string $field): Numeric {
        return $this->addRule('lte:'.$field);
    }

    // The field must be less than or equal to a maximum value.
    public function max(num $value): Numeric {
        return $this->addRule('max:'.(string)$value);
    }

    // The integer under validation must have a maximum number of digits.
    public function maxDigits(int $value): Numeric {
        return $this->addRule('max_digits:'.(string)$value);
    }

    // The field must have a minimum value.
    public function min(num $value): Numeric {
        return $this->addRule('min:'.(string)$value);
    }

    // The integer under validation must have a minimum number of digits.
    public function minDigits(int $value): Numeric {
        return $this->addRule('min_digits:'.(string)$value);
    }

    // The field must be a multiple of value.
    public function multipleOf(num $value): Numeric {
        return $this->addRule('multiple_of:'.(string)$value);
    }

    // The given field must match the field under validation.
    public function same(string $field): Numeric {
        return $this->addRule('same:'.$field);
    }

    // The field must match the given value.
    public function exactly(int $value): Numeric {
        return $this->integer()->addRule('size:'.(string)$value);
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return Str\join(Vec\unique($this->constraints), '|');
    }

    // Add custom rules to the validation rules array.
    protected function addRule(
        \HackCompat\Validation\RuleFields $rules,
    ): Numeric {
        $this->constraints = Vec\concat(
            $this->constraints,
            $rules is string ? vec[$rules] : vec($rules),
        );

        return $this;
    }
}
