namespace Illuminate\Validation\Concerns;

use namespace HH\Lib\{C, Regex, Str, Vec};

// Builds the message for a failed rule: an inline custom message, then the
// default English message for the rule, with its placeholders replaced.
// There is no translator yet, so the defaults come from
// HackCompat\Validation\Messages and translation lookups are skipped.
trait FormatsMessages {
    use ReplacesAttributes;

    protected vec<string> $sizeRules =
        vec['Size', 'Between', 'Min', 'Max', 'Gt', 'Lt', 'Gte', 'Lte'];
    public dict<string, string> $customMessages = dict[];
    public dict<string, string> $fallbackMessages = dict[];
    public dict<string, string> $customAttributes = dict[];
    public dict<string, dict<string, string>> $customValues = dict[];
    public dict<string, \Illuminate\Validation\ValidatorReplacer> $replacers =
        dict[];
    // Wildcard patterns and the attributes they expanded to.
    protected dict<string, keyset<string>> $implicitAttributes = dict[];
    protected ?(function(string): string) $implicitAttributesFormatter = null;

    abstract public function hasRule(
        string $attribute,
        \Illuminate\Validation\RuleNames $rules,
    ): bool;
    abstract protected function getPrimaryAttribute(string $attribute): string;
    // The numeric rules, including size rules that compare numbers on this run.
    abstract protected function currentNumericRules(): vec<string>;

    protected function getMessage(string $attribute, string $rule): string {
        $inline = $this->getInlineMessage($attribute, $rule);
        if ($inline is nonnull) return $inline;
        $lowerRule = self::snake($rule);
        if (C\contains($this->sizeRules, $rule))
            return $this->getSizeMessage($attribute, $rule);
        $message = \HackCompat\Validation\Messages::EN[$lowerRule] ?? null;
        if ($message is nonnull) return $message;
        return $this->getFromLocalArray(
            $attribute,
            $lowerRule,
            $this->fallbackMessages,
        ) ??
            'validation.'.$lowerRule;
    }

    protected function getInlineMessage(
        string $attribute,
        string $rule,
    ): ?string {
        $lowerRule = self::snake($rule);
        if (C\contains($this->sizeRules, $rule)) {
            $typed = $this->getFromLocalArray(
                $attribute,
                $lowerRule.'.'.$this->getAttributeType($attribute),
            );
            if ($typed is nonnull) return $typed;
        }
        return $this->getFromLocalArray($attribute, $lowerRule);
    }

    // Looks up "attribute.rule", then "rule", then "attribute", where custom
    // keys may use * for one path segment.
    protected function getFromLocalArray(
        string $attribute,
        string $lowerRule,
        ?dict<string, string> $source = null,
    ): ?string {
        $source = $source ?? $this->customMessages;
        $keys = vec[$attribute.'.'.$lowerRule, $lowerRule, $attribute];
        foreach ($keys as $key) {
            foreach ($source as $sourceKey => $message) {
                if (self::keyMatches($sourceKey, $key)) return $message;
            }
        }
        return null;
    }

    protected function getSizeMessage(string $attribute, string $rule): string {
        $key = self::snake($rule).'.'.$this->getAttributeType($attribute);
        return \HackCompat\Validation\Messages::EN[$key] ?? 'validation.'.$key;
    }

    protected function getAttributeType(string $attribute): string {
        if ($this->hasRule($attribute, $this->currentNumericRules()))
            return 'numeric';
        if ($this->hasRule($attribute, vec['Array', 'List'])) return 'array';
        if ($this->getValue($attribute) is \Illuminate\Http\UploadedFile)
            return 'file';
        return 'string';
    }

    protected function replaceIndexPlaceholder(
        string $message,
        string $attribute,
    ): string {
        return $this->replaceIndexOrPositionPlaceholder(
            $message,
            $attribute,
            'index',
        );
    }

    protected function replacePositionPlaceholder(
        string $message,
        string $attribute,
    ): string {
        return $this->replaceIndexOrPositionPlaceholder(
            $message,
            $attribute,
            'position',
            $segment ==> (string)($segment + 1),
        );
    }

    protected function replaceOrdinalPositionPlaceholder(
        string $message,
        string $attribute,
    ): string {
        return $this->replaceIndexOrPositionPlaceholder(
            $message,
            $attribute,
            'ordinal-position',
            $segment ==> self::ordinal($segment + 1),
        );
    }

    protected function replaceIndexOrPositionPlaceholder(
        string $message,
        string $attribute,
        string $placeholder,
        ?(function(int): string) $modifier = null,
    ): string {
        $lower = Str\lowercase($message);
        if (
            !Str\contains($lower, ':'.$placeholder) &&
            !Str\contains($lower, '-'.$placeholder)
        ) return $message;
        $modifier = $modifier ?? ($value ==> (string)$value);
        $numericIndex = 1;
        foreach (Str\split($attribute, '.') as $segment) {
            if (!Regex\matches($segment, re"/^\d+$/")) continue;
            $replacement = $modifier((int)$segment);
            if ($numericIndex === 1)
                $message =
                    Str\replace_ci($message, ':'.$placeholder, $replacement);
            $message = Str\replace_ci(
                $message,
                ':'.
                $this->numberToIndexOrPositionWord($numericIndex).
                '-'.
                $placeholder,
                $replacement,
            );
            $numericIndex++;
        }
        return $message;
    }

    protected function numberToIndexOrPositionWord(int $value): string {
        return vec[
            'first',
            'second',
            'third',
            'fourth',
            'fifth',
            'sixth',
            'seventh',
            'eighth',
            'ninth',
            'tenth',
        ][$value - 1] ??
            'other';
    }

    protected function replaceInputPlaceholder(
        string $message,
        string $attribute,
    ): string {
        if (!Str\contains($message, ':input')) return $message;
        $value = $this->getValue($attribute);
        if (
            $value is null ||
            $value is string ||
            $value is num ||
            $value is bool
        )
            $message = Str\replace(
                $message,
                ':input',
                $this->getDisplayableValue($attribute, $value),
            );
        return $message;
    }

    public function getDisplayableAttribute(string $attribute): string {
        $primary = $this->getPrimaryAttribute($attribute);
        $names = $attribute !== $primary
            ? vec[$attribute, $primary]
            : vec[$attribute];
        foreach ($names as $name) {
            $inline = $this->getAttributeFromLocalArray($name);
            if ($inline is nonnull && $inline !== '') return $inline;
        }
        if (C\contains_key($this->implicitAttributes, $primary)) {
            $formatter = $this->implicitAttributesFormatter;
            return $formatter is null ? $attribute : $formatter($attribute);
        }
        return Str\replace(self::snake($attribute), '_', ' ');
    }

    protected function getAttributeFromLocalArray(string $attribute): ?string {
        $source = $this->customAttributes;
        $exact = $source[$attribute] ?? null;
        if ($exact is nonnull) return $exact;
        foreach ($source as $key => $name) {
            if (Str\contains($key, '*') && self::keyMatches($key, $attribute))
                return $name;
        }
        return null;
    }

    protected function replaceAttributePlaceholder(
        string $message,
        string $value,
    ): string {
        return Str\replace_every($message, dict[
            ':attribute' => $value,
            ':ATTRIBUTE' => (string)\mb_strtoupper($value, 'UTF-8'),
            ':Attribute' => self::ucfirst($value),
        ]);
    }

    public function getDisplayableValue(
        string $attribute,
        mixed $value,
    ): string {
        if ($value is arraykey) {
            $custom = $this->customValues[$attribute][(string)$value] ?? null;
            if ($custom is nonnull) return $custom;
        }
        if ($value is Container<_>) return 'array';
        if ($value is bool) return $value ? 'true' : 'false';
        if ($value is null) return 'empty';
        if ($value is string) return $value;
        if ($value is num) return (string)$value;
        return '';
    }

    protected function getAttributeList(vec<string> $values): vec<string> {
        return
            Vec\map($values, $value ==> $this->getDisplayableAttribute($value));
    }

    // Laravel's Str::snake for rule and attribute names.
    private static function snake(string $value): string {
        if (Str\lowercase($value) === $value) return $value;
        $value = Regex\replace($value, re"/\s+/u", '');
        return (string)\mb_strtolower(
            Regex\replace($value, re"/(.)(?=[A-Z])/u", '\1_'),
            'UTF-8',
        );
    }

    private static function ucfirst(string $value): string {
        if ($value === '') return '';
        return (string)\mb_strtoupper(
            (string)\mb_substr($value, 0, 1, 'UTF-8'),
            'UTF-8',
        ).
            (string)\mb_substr($value, 1, null, 'UTF-8');
    }

    private static function ordinal(int $number): string {
        $suffix = 'th';
        if ($number % 100 < 11 || $number % 100 > 13) {
            switch ($number % 10) {
                case 1:
                    $suffix = 'st';
                    break;
                case 2:
                    $suffix = 'nd';
                    break;
                case 3:
                    $suffix = 'rd';
                    break;
                default:
                    break;
            }
        }
        return (string)$number.$suffix;
    }

    // Whether a custom message or attribute key names $key, where * in the
    // custom key matches one path segment.
    private static function keyMatches(string $pattern, string $key): bool {
        if (!Str\contains($pattern, '*')) return $pattern === $key;
        $regex = '#^'.
            Str\replace((string)\preg_quote($pattern, '#'), '\\*', '([^.]*)').
            '\z#u';
        return \preg_match($regex, $key) === 1;
    }
}
