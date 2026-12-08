namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};

// A date: a DateTimeInterface, or a date string or field name.
case type DateRuleValue = \DateTimeInterface | string;

// Laravel's Illuminate\Validation\Rules\Date, made by Rule::date().
final class Date implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable;

    // The format of the date.
    protected ?string $format = null;

    // The constraints for the date rule.
    protected vec<string> $constraints = vec[];

    // Ensure the date has the given format.
    public function format(string $format): this {
        $this->format = $format;

        return $this;
    }

    // Ensure the date is before today.
    public function beforeToday(): this {
        return $this->before('today');
    }

    // Ensure the date is after today.
    public function afterToday(): this {
        return $this->after('today');
    }

    // Ensure the date is on or before today.
    public function todayOrBefore(): this {
        return $this->beforeOrEqual('today');
    }

    // Ensure the date is on or after today.
    public function todayOrAfter(): this {
        return $this->afterOrEqual('today');
    }

    // Ensure the date is before the current time.
    public function past(): this {
        return $this->before('now');
    }

    // Ensure the date is after the current time.
    public function future(): this {
        return $this->after('now');
    }

    // Ensure the date is on or before the current time.
    public function nowOrPast(): this {
        return $this->beforeOrEqual('now');
    }

    // Ensure the date is on or after the current time.
    public function nowOrFuture(): this {
        return $this->afterOrEqual('now');
    }

    // Ensure the date is before the specified date or date field.
    public function before(DateRuleValue $date): this {
        return $this->addRule('before:'.$this->formatDate($date));
    }

    // Ensure the date is after the specified date or date field.
    public function after(DateRuleValue $date): this {
        return $this->addRule('after:'.$this->formatDate($date));
    }

    // Ensure the date is on or before the specified date or date field.
    public function beforeOrEqual(DateRuleValue $date): this {
        return $this->addRule('before_or_equal:'.$this->formatDate($date));
    }

    // Ensure the date is on or after the given date or date field.
    public function afterOrEqual(DateRuleValue $date): this {
        return $this->addRule('after_or_equal:'.$this->formatDate($date));
    }

    // Ensure the date is between two dates or date fields.
    public function between(DateRuleValue $from, DateRuleValue $to): this {
        return $this->after($from)->before($to);
    }

    // Ensure the date is between or equal to two dates or date fields.
    public function betweenOrEqual(
        DateRuleValue $from,
        DateRuleValue $to,
    ): this {
        return $this->afterOrEqual($from)->beforeOrEqual($to);
    }

    // Ensure the date is equal to the specified date or date field.
    public function equals(DateRuleValue $date): this {
        return $this->addRule('date_equals:'.$this->formatDate($date));
    }

    // Add custom rules to the validation rules array.
    protected function addRule(\HackCompat\Validation\RuleFields $rules): this {
        $this->constraints = Vec\concat(
            $this->constraints,
            $rules is string ? vec[$rules] : vec($rules),
        );

        return $this;
    }

    // Format the date for the validation rule.
    protected function formatDate(DateRuleValue $date): string {
        return $date is \DateTimeInterface
            ? $date->format($this->format ?? 'Y-m-d') as string
            : $date;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        $format = $this->format;
        return Str\join(
            Vec\concat(
                vec[$format is null ? 'date' : 'date_format:'.$format],
                $this->constraints,
            ),
            '|',
        );
    }
}
