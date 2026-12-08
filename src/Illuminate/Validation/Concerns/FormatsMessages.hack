namespace Illuminate\Validation\Concerns;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Support\Arr;

// Builds the message for a failed rule as Laravel does: an inline custom
// message, then the translator's validation.custom lines, then its
// validation.{rule} line (by attribute type for size rules), then the
// fallback messages, with the placeholders replaced.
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
    abstract public function getTranslator(
    ): \Illuminate\Contracts\Translation\Translator;
    // The numeric rules, including size rules that compare numbers on this run.
    abstract protected function currentNumericRules(): vec<string>;

    // Get the validation message for an attribute and rule.
    protected function getMessage(string $attribute, string $rule): string {
        $inlineMessage = $this->getInlineMessage($attribute, $rule);

        // First we will retrieve the custom message for the validation rule if one
        // exists. If a custom validation message is being used we'll return the
        // custom message, otherwise we'll keep searching for a valid message.
        if ($inlineMessage is nonnull) return $inlineMessage;

        $lowerRule = self::snake($rule);
        $customKey = 'validation.custom.'.$attribute.'.'.$lowerRule;
        $isSizeRule = C\contains($this->sizeRules, $rule);

        $customMessage = $this->getCustomMessageFromTranslator(
            $isSizeRule
                ? vec[
                    $customKey.'.'.$this->getAttributeType($attribute),
                    $customKey,
                ]
                : vec[$customKey],
        );

        // First we check for a custom defined validation message for the attribute
        // and rule. This allows the developer to specify specific messages for
        // only some attributes and rules that need to get specially formed.
        if ($customMessage !== $customKey) return $customMessage;

        // If the rule being validated is a "size" rule, we will need to gather the
        // specific error message for the type of attribute being validated such
        // as a number, file or string which all have different message types.
        if ($isSizeRule) return $this->getSizeMessage($attribute, $rule);

        // Finally, if no developer specified messages have been set, and no other
        // special messages apply for this rule, we will just pull the default
        // messages out of the translator service for this validation rule.
        $key = 'validation.'.$lowerRule;
        $value = $this->getTranslator()->get($key);
        if ($value is string && $value !== $key) return $value;

        $fallback = $this->getFromLocalArray(
            $attribute,
            $lowerRule,
            $this->fallbackMessages,
        );
        return ($fallback is null || $fallback === '') ? $key : $fallback;
    }

    // Get the proper inline error message for standard and size rules.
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
        if ($this->getAttributeType($attribute) !== 'file') {
            // The snake-cased class basename, such as "any_of" for
            // Illuminate\Validation\Rules\AnyOf.
            $shortRule = $attribute.
                '.'.
                \Illuminate\Support\Str::snake(
                    \basename(Str\replace($lowerRule, '\\', '/')),
                );
            if (!C\contains($keys, $shortRule)) $keys[] = $shortRule;
        }
        foreach ($keys as $key) {
            foreach ($source as $sourceKey => $message) {
                if (self::keyMatches($sourceKey, $key)) return $message;
            }
        }
        return null;
    }

    // Get the custom error message from the translator: the first of the
    // keys with a line, matching * in validation.custom keys, or the last
    // key.
    protected function getCustomMessageFromTranslator(
        vec<string> $keys,
    ): string {
        $translator = $this->getTranslator();
        foreach ($keys as $key) {
            $message = $translator->get($key);
            if ($message is string && $message !== $key) return $message;

            // If an exact match was not found for the key, we will collapse all of these
            // messages and loop through them and try to find a wildcard match for the
            // given key. Otherwise, we will simply return the key's value back out.
            $shortKey = Regex\replace($key, re"/^validation\.custom\./", '');

            $custom = $translator->get('validation.custom');
            $message = $this->getWildcardCustomMessages(
                $custom is KeyedContainer<_, _> ? Arr::dot($custom) : dict[],
                $shortKey,
                $key,
            );

            if ($message !== $key) return $message;
        }

        return C\lastx($keys);
    }

    // Check the given messages for a wildcard key.
    protected function getWildcardCustomMessages(
        dict<arraykey, mixed> $messages,
        string $search,
        string $default,
    ): string {
        foreach ($messages as $key => $message) {
            $key = (string)$key;
            if (
                $message is string &&
                (
                    $search === $key ||
                    (
                        Str\contains($key, '*') &&
                        \Illuminate\Support\Str::is($key, $search)
                    )
                )
            ) return $message;
        }

        return $default;
    }

    // Get the proper error message for an attribute and size rule.
    protected function getSizeMessage(string $attribute, string $rule): string {
        // There are three different types of size validations. The attribute may be
        // either a number, file, or string so we will check a few things to know
        // which type of value it is and return the correct line for that type.
        $key = 'validation.'.
            self::snake($rule).
            '.'.
            $this->getAttributeType($attribute);
        $message = $this->getTranslator()->get($key);
        return $message is string ? $message : $key;
    }

    protected function getAttributeType(string $attribute): string {
        if ($this->hasRule($attribute, $this->currentNumericRules()))
            return 'numeric';
        if ($this->hasRule($attribute, vec['Array', 'List'])) return 'array';
        if ($this->getValue($attribute) is \Illuminate\Http\UploadedFile)
            return 'file';
        return 'string';
    }

    // Replace all error message place-holders with actual values.
    public function makeReplacements(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $message = $this->replaceAttributePlaceholder(
            $message,
            $this->getDisplayableAttribute($attribute),
        );
        $message = $this->replaceInputPlaceholder($message, $attribute);
        $message = $this->replaceIndexPlaceholder($message, $attribute);
        $message = $this->replacePositionPlaceholder($message, $attribute);
        $message =
            $this->replaceOrdinalPositionPlaceholder($message, $attribute);
        $lowerRule = self::snake($rule);
        if (C\contains_key($this->replacers, $lowerRule))
            return $this->callReplacer(
                $message,
                $attribute,
                $lowerRule,
                $parameters,
                $this as \Illuminate\Validation\Validator,
            );
        return $this->replaceForRule($message, $attribute, $rule, $parameters);
    }

    // PHP Laravel calls "replace{$rule}" when it exists. Hack has no dynamic
    // method calls, so the rules with placeholders are listed here.
    private function replaceForRule(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        switch ($rule) {
            case 'AcceptedIf':
                return $this->replaceAcceptedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DeclinedIf':
                return $this->replaceDeclinedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Between':
                return $this->replaceBetween(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DateFormat':
                return $this->replaceDateFormat(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Decimal':
                return $this->replaceDecimal(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Different':
                return $this->replaceDifferent(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Digits':
                return $this->replaceDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DigitsBetween':
                return $this->replaceDigitsBetween(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Encoding':
                return $this->replaceEncoding(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Min':
                return
                    $this->replaceMin($message, $attribute, $rule, $parameters);
            case 'MinDigits':
                return $this->replaceMinDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Max':
                return
                    $this->replaceMax($message, $attribute, $rule, $parameters);
            case 'MaxDigits':
                return $this->replaceMaxDigits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingIf':
                return $this->replaceMissingIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingUnless':
                return $this->replaceMissingUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingWith':
                return $this->replaceMissingWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MissingWithAll':
                return $this->replaceMissingWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'MultipleOf':
                return $this->replaceMultipleOf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'In':
                return
                    $this->replaceIn($message, $attribute, $rule, $parameters);
            case 'Mimes':
                return $this->replaceMimes(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Mimetypes':
                return $this->replaceMimetypes(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Extensions':
                return $this->replaceExtensions(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Dimensions':
                return $this->replaceDimensions(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'NotIn':
                return $this->replaceNotIn(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'InArray':
                return $this->replaceInArray(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'InArrayKeys':
                return $this->replaceInArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ArrayKeys':
                return $this->replaceArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredArrayKeys':
                return $this->replaceRequiredArrayKeys(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentIf':
                return $this->replacePresentIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentUnless':
                return $this->replacePresentUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentWith':
                return $this->replacePresentWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'PresentWithAll':
                return $this->replacePresentWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWith':
                return $this->replaceRequiredWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithAll':
                return $this->replaceRequiredWithAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithout':
                return $this->replaceRequiredWithout(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredWithoutAll':
                return $this->replaceRequiredWithoutAll(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Size':
                return $this->replaceSize(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Gt':
                return
                    $this->replaceGt($message, $attribute, $rule, $parameters);
            case 'Lt':
                return
                    $this->replaceLt($message, $attribute, $rule, $parameters);
            case 'Gte':
                return
                    $this->replaceGte($message, $attribute, $rule, $parameters);
            case 'Lte':
                return
                    $this->replaceLte($message, $attribute, $rule, $parameters);
            case 'RequiredIf':
                return $this->replaceRequiredIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredIfAccepted':
                return $this->replaceRequiredIfAccepted(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredIfDeclined':
                return $this->replaceRequiredIfDeclined(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'RequiredUnless':
                return $this->replaceRequiredUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIf':
                return $this->replaceProhibitedIf(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIfAccepted':
                return $this->replaceProhibitedIfAccepted(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedIfDeclined':
                return $this->replaceProhibitedIfDeclined(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'ProhibitedUnless':
                return $this->replaceProhibitedUnless(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Prohibits':
                return $this->replaceProhibits(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Same':
                return $this->replaceSame(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'Before':
                return $this->replaceBefore(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'BeforeOrEqual':
                return $this->replaceBeforeOrEqual(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'After':
                return $this->replaceAfter(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'AfterOrEqual':
                return $this->replaceAfterOrEqual(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DateEquals':
                return $this->replaceDateEquals(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'EndsWith':
                return $this->replaceEndsWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntEndWith':
                return $this->replaceDoesntEndWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'StartsWith':
                return $this->replaceStartsWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntStartWith':
                return $this->replaceDoesntStartWith(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            case 'DoesntContain':
                return $this->replaceDoesntContain(
                    $message,
                    $attribute,
                    $rule,
                    $parameters,
                );
            default:
                return $message;
        }
    }

    // Call a custom validator message replacer.
    protected function callReplacer(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
        \Illuminate\Validation\Validator $validator,
    ): string {
        return $this->replacers[$rule](
            $message,
            $attribute,
            $rule,
            $parameters,
            $validator,
        );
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
            // The developer may dynamically specify the array of custom attributes on this
            // validator instance. If the attribute exists in this array it is used over
            // the other ways of pulling the attribute name for this given attributes.
            $inline = $this->getAttributeFromLocalArray($name);
            if ($inline is nonnull && $inline !== '' && $inline !== '0')
                return $inline;

            // We allow for a developer to specify language lines for any attribute in this
            // application, which allows flexibility for displaying a unique displayable
            // version of the attribute name instead of the name used in an HTTP POST.
            $translated = $this->getAttributeFromTranslations($name);
            if (
                $translated is nonnull &&
                $translated !== '' &&
                $translated !== '0'
            )
                return $translated;
        }

        // When no language line has been specified for the attribute and it is also
        // an implicit attribute we will display the raw attribute's name and not
        // modify it with any of these replacements before we display the name.
        if (C\contains_key($this->implicitAttributes, $primary)) {
            $formatter = $this->implicitAttributesFormatter;
            return $formatter is null ? $attribute : $formatter($attribute);
        }
        return Str\replace(self::snake($attribute), '_', ' ');
    }

    // Get the given attribute from the attribute translations.
    protected function getAttributeFromTranslations(string $name): ?string {
        $attributes = $this->getTranslator()->get('validation.attributes');
        if (!($attributes is KeyedContainer<_, _>)) return null;

        return $this->getAttributeFromLocalArray($name, Arr::dot($attributes));
    }

    // Get the custom name for an attribute if it exists in the given array,
    // where * in a key matches one path segment.
    protected function getAttributeFromLocalArray(
        string $attribute,
        ?KeyedContainer<arraykey, mixed> $source = null,
    ): ?string {
        $source = ($source is null || C\is_empty($source))
            ? $this->customAttributes
            : $source;
        $exact = $source[$attribute] ?? null;
        if ($exact is nonnull) return $exact is string ? $exact : null;
        foreach ($source as $key => $name) {
            $key = (string)$key;
            if (Str\contains($key, '*') && self::keyMatches($key, $attribute))
                return $name is string ? $name : null;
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

        $key = 'validation.values.'.$attribute.'.'.self::keySegment($value);
        $line = $this->getTranslator()->get($key);
        if ($line is string && $line !== $key) return $line;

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

    // PHP's string interpolation of a scalar value: true is "1", false and
    // null are "".
    private static function keySegment(mixed $value): string {
        if ($value is bool) return $value ? '1' : '';
        if ($value is string) return $value;
        if ($value is num) return (string)$value;
        return '';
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
