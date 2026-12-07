namespace Illuminate\Validation\Concerns;

use namespace HH\Lib\{C, Str, Vec};

// Fills each rule's message placeholders (:min, :other, :values...).
// FormatsMessages::makeReplacements picks the method for a rule.
trait ReplacesAttributes {
    abstract public function getValue(string $attribute): mixed;
    abstract public function getDisplayableAttribute(string $attribute): string;
    abstract public function getDisplayableValue(
        string $attribute,
        mixed $value,
    ): string;
    abstract protected function getAttributeList(
        vec<string> $values,
    ): vec<string>;
    abstract protected function getSize(string $attribute, mixed $value): ?num;

    protected function replaceAcceptedIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $value = $this->getDisplayableValue(
            $parameters[0],
            $this->getValue($parameters[0]),
        );
        return $this->replaceWhileKeepingCase($message, dict[
            'other' => $this->getDisplayableAttribute($parameters[0]),
            'value' => $value,
        ]);
    }

    protected function replaceDeclinedIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceAcceptedIf($message, $attribute, $rule, $parameters);
    }

    protected function replaceBetween(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace_every($message, dict[
            ':min' => $parameters[0] ?? '',
            ':max' => $parameters[1] ?? '',
        ]);
    }

    protected function replaceDateFormat(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':format', $parameters[0]);
    }

    protected function replaceDecimal(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace(
            $message,
            ':decimal',
            C\contains_key($parameters, 1)
                ? $parameters[0].'-'.$parameters[1]
                : $parameters[0],
        );
    }

    protected function replaceDifferent(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceSame($message, $attribute, $rule, $parameters);
    }

    protected function replaceDigits(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':digits', $parameters[0]);
    }

    protected function replaceDigitsBetween(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceBetween($message, $attribute, $rule, $parameters);
    }

    protected function replaceEncoding(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':encoding', $parameters[0]);
    }

    protected function replaceMin(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':min', $parameters[0]);
    }

    protected function replaceMinDigits(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':min', $parameters[0]);
    }

    protected function replaceMax(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':max', $parameters[0]);
    }

    protected function replaceMaxDigits(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':max', $parameters[0]);
    }

    protected function replaceMissingIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceAcceptedIf($message, $attribute, $rule, $parameters);
    }

    protected function replaceMissingUnless(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace_every($message, dict[
            ':other' => $this->getDisplayableAttribute($parameters[0]),
            ':value' => $this->getDisplayableValue(
                $parameters[0],
                $parameters[1] ?? null,
            ),
        ]);
    }

    protected function replaceMissingWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceListKeepingCase(
            $message,
            'values',
            $this->getAttributeList($parameters),
            ' / ',
        );
    }

    protected function replaceMissingWithAll(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceMissingWith($message, $attribute, $rule, $parameters);
    }

    protected function replaceMultipleOf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':value', $parameters[0] ?? '');
    }

    protected function replaceMimes(
        string $message,
        string $_attribute,
        string $_rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':values', Str\join($parameters, ', '));
    }

    protected function replaceMimetypes(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceMimes($message, $attribute, $rule, $parameters);
    }

    protected function replaceExtensions(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceMimes($message, $attribute, $rule, $parameters);
    }

    protected function replaceDimensions(
        string $message,
        string $_attribute,
        string $_rule,
        vec<string> $parameters,
    ): string {
        foreach ($parameters as $parameter) {
            $pair = Str\split($parameter, '=', 2);
            if (C\count($pair) === 2)
                $message = Str\replace($message, ':'.$pair[0], $pair[1]);
        }
        return $message;
    }

    protected function replaceIn(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceListKeepingCase(
            $message,
            'values',
            Vec\map(
                $parameters,
                $parameter ==>
                    $this->getDisplayableValue($attribute, $parameter),
            ),
            ', ',
        );
    }

    protected function replaceNotIn(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceInArray(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceWhileKeepingCase($message, dict[
            'other' => $this->getDisplayableAttribute($parameters[0]),
        ]);
    }

    protected function replaceInArrayKeys(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceArrayKeys(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $message = $this->replaceIn($message, $attribute, $rule, $parameters);
        $value = $this->getValue($attribute);
        $unexpected = vec[];
        if ($value is KeyedContainer<_, _>) {
            $allowed = keyset($parameters);
            foreach ($value as $key => $_) {
                if (!C\contains_key($allowed, (string)$key))
                    $unexpected[] =
                        $this->getDisplayableValue($attribute, $key);
            }
        }
        return $this->replaceWhileKeepingCase($message, dict[
            'unexpected' => Str\join($unexpected, ', '),
        ]);
    }

    protected function replaceRequiredArrayKeys(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replacePresentIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceAcceptedIf($message, $attribute, $rule, $parameters);
    }

    protected function replacePresentUnless(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceMissingUnless(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replacePresentWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceMissingWith($message, $attribute, $rule, $parameters);
    }

    protected function replacePresentWithAll(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceMissingWith($message, $attribute, $rule, $parameters);
    }

    protected function replaceRequiredWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceMissingWith($message, $attribute, $rule, $parameters);
    }

    protected function replaceRequiredWithAll(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredWith(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceRequiredWithout(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredWith(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceRequiredWithoutAll(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredWith(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceSize(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return Str\replace($message, ':size', $parameters[0]);
    }

    protected function replaceGt(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $value = $this->getValue($parameters[0]);
        if ($value is null)
            return Str\replace(
                $message,
                ':value',
                $this->getDisplayableAttribute($parameters[0]),
            );
        $size = $this->getSize($attribute, $value);
        return
            Str\replace($message, ':value', $size is null ? '' : (string)$size);
    }

    protected function replaceLt(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceGt($message, $attribute, $rule, $parameters);
    }

    protected function replaceGte(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceGt($message, $attribute, $rule, $parameters);
    }

    protected function replaceLte(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceGt($message, $attribute, $rule, $parameters);
    }

    protected function replaceRequiredIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceAcceptedIf($message, $attribute, $rule, $parameters);
    }

    protected function replaceRequiredIfAccepted(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceWhileKeepingCase($message, dict[
            'other' => $this->getDisplayableAttribute($parameters[0]),
        ]);
    }

    protected function replaceRequiredIfDeclined(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredIfAccepted(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceRequiredUnless(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $values = Vec\map(
            Vec\slice($parameters, 1),
            $value ==> $this->getDisplayableValue($parameters[0], $value),
        );
        $message = $this->replaceWhileKeepingCase($message, dict[
            'other' => $this->getDisplayableAttribute($parameters[0]),
        ]);
        return $this->replaceListKeepingCase($message, 'values', $values, ', ');
    }

    protected function replaceProhibitedIf(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return
            $this->replaceAcceptedIf($message, $attribute, $rule, $parameters);
    }

    protected function replaceProhibitedIfAccepted(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredIfAccepted(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceProhibitedIfDeclined(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredIfAccepted(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceProhibitedUnless(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceRequiredUnless(
            $message,
            $attribute,
            $rule,
            $parameters,
        );
    }

    protected function replaceProhibits(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceListKeepingCase(
            $message,
            'other',
            $this->getAttributeList($parameters),
            ' / ',
        );
    }

    protected function replaceSame(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceWhileKeepingCase($message, dict[
            'other' => $this->getDisplayableAttribute($parameters[0]),
        ]);
    }

    protected function replaceBefore(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        $date = \strtotime($parameters[0]);
        return Str\replace(
            $message,
            ':date',
            $date is int && $date !== 0
                ? $this->getDisplayableValue($attribute, $parameters[0])
                : $this->getDisplayableAttribute($parameters[0]),
        );
    }

    protected function replaceBeforeOrEqual(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceBefore($message, $attribute, $rule, $parameters);
    }

    protected function replaceAfter(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceBefore($message, $attribute, $rule, $parameters);
    }

    protected function replaceAfterOrEqual(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceBefore($message, $attribute, $rule, $parameters);
    }

    protected function replaceDateEquals(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceBefore($message, $attribute, $rule, $parameters);
    }

    protected function replaceEndsWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceDoesntEndWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceStartsWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceDoesntStartWith(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    protected function replaceDoesntContain(
        string $message,
        string $attribute,
        string $rule,
        vec<string> $parameters,
    ): string {
        return $this->replaceIn($message, $attribute, $rule, $parameters);
    }

    // Replaces :name, :NAME and :Name with the value in the same case.
    private function replaceWhileKeepingCase(
        string $message,
        dict<string, string> $mapping,
    ): string {
        $replacements = dict[];
        foreach ($mapping as $placeholder => $value) {
            $replacements[':'.$placeholder] = $value;
            $replacements[':'.(string)\mb_strtoupper($placeholder, 'UTF-8')] =
                (string)\mb_strtoupper($value, 'UTF-8');
            $replacements[':'.self::upperFirst($placeholder)] =
                self::upperFirst($value);
        }
        return Str\replace_every($message, $replacements);
    }

    private function replaceListKeepingCase(
        string $message,
        string $placeholder,
        vec<string> $values,
        string $glue,
    ): string {
        return Str\replace_every($message, dict[
            ':'.$placeholder => Str\join($values, $glue),
            ':'.(string)\mb_strtoupper($placeholder, 'UTF-8') =>
                (string)\mb_strtoupper(Str\join($values, $glue), 'UTF-8'),
            ':'.self::upperFirst($placeholder) =>
                Str\join(Vec\map($values, $v ==> self::upperFirst($v)), $glue),
        ]);
    }

    private static function upperFirst(string $value): string {
        if ($value === '') return '';
        return (string)\mb_strtoupper(
            (string)\mb_substr($value, 0, 1, 'UTF-8'),
            'UTF-8',
        ).
            (string)\mb_substr($value, 1, null, 'UTF-8');
    }
}
