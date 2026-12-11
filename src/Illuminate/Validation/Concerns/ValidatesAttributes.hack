namespace Illuminate\Validation\Concerns;

use namespace HH\Lib\{C, Dict, Math, Regex, Str, Vec};

// Laravel's named rules. Each check returns whether the value passes. Rules
// that read other fields take their names as parameters, as in "same:other".
//
// Differences from PHP Laravel: numbers are compared as floats instead of
// arbitrary-precision decimals, dates are parsed with DateTimeImmutable
// instead of Carbon, email's rfc and strict checks are a hand-written
// parser following egulias/email-validator and spoof is an ICU-style
// "highly restrictive" script check (HHVM has no Spoofchecker), and the
// database (exists, unique) and current-password rules are asynchronous
// checks on Validator (see Validator::validateExists) rather than methods
// here. distinct's ignore_case
// folds case by lowercasing the uppercase form, as HHVM has no
// MB_CASE_FOLD_SIMPLE.
trait ValidatesAttributes {
    protected vec<string> $numericRules = vec['Numeric', 'Integer', 'Decimal'];
    protected dict<string, dict<string, mixed>> $distinctValues = dict[];
    protected dict<string, dict<string, dict<string, dict<string, mixed>>>>
        $distinctValueGroups = dict[];
    protected ?(function(int, string, string): bool)
        $ensureExponentWithinAllowedRangeUsing = null;
    protected static bool $fakeDnsLookups = false;

    abstract public function getData(): dict<arraykey, mixed>;
    abstract public function getValue(string $attribute): mixed;
    abstract protected function hasValue(string $attribute): bool;
    abstract public function hasRule(
        string $attribute,
        \Illuminate\Validation\RuleNames $rules,
    ): bool;
    abstract protected function getRule(
        string $attribute,
        \Illuminate\Validation\RuleNames $rules,
    ): ?(string, vec<string>);
    abstract protected function getPrimaryAttribute(string $attribute): string;

    public function validateAccepted(string $attribute, mixed $value): bool {
        return $this->validateRequired($attribute, $value) &&
            self::isAcceptable($value, true);
    }

    public function validateAcceptedIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'accepted_if');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateAccepted($attribute, $value);
        return true;
    }

    public function validateDeclined(string $attribute, mixed $value): bool {
        return $this->validateRequired($attribute, $value) &&
            self::isAcceptable($value, false);
    }

    public function validateDeclinedIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'declined_if');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateDeclined($attribute, $value);
        return true;
    }

    private static function isAcceptable(mixed $value, bool $accepted): bool {
        if ($value is bool) return $value === $accepted;
        if ($value is int) return $value === ($accepted ? 1 : 0);
        return $value is string &&
            C\contains(
                $accepted
                    ? keyset['yes', 'on', '1', 'true']
                    : keyset['no', 'off', '0', 'false'],
                $value,
            );
    }

    public function validateActiveUrl(string $attribute, mixed $value): bool {
        if (!($value is string)) return false;
        $host = \parse_url($value, \PHP_URL_HOST);
        if (!($host is string) || $host === '') return false;
        try {
            $records = $this->getDnsRecords($host.'.', \DNS_A | \DNS_AAAA);
            return $records is Container<_> && !C\is_empty($records);
        } catch (\Exception $_) {
            return false;
        }
    }

    protected function getDnsRecords(string $hostname, int $type): mixed {
        if (self::$fakeDnsLookups) {
            $hostname = Str\trim_right($hostname, '.');
            if (
                !Regex\matches(
                    $hostname,
                    re"/^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$/i",
                ) ||
                \filter_var($hostname, \FILTER_VALIDATE_IP) !== false
            ) return false;
            return vec[dict[
                'host' => $hostname,
                'class' => 'IN',
                'ttl' => 60,
                'type' => 'A',
                'ip' => '127.0.0.1',
            ]];
        }
        $_authns = null;
        $_addtl = null;
        return \dns_get_record($hostname, $type, inout $_authns, inout $_addtl);
    }

    public function validateAscii(string $attribute, mixed $value): bool {
        return
            $value is string && Regex\matches($value, re"/\A[[:ascii:]]*\z/");
    }

    public function validateBase64(string $attribute, mixed $value): bool {
        if (!($value is string) || $value === '') return false;
        $decoded = \base64_decode($value, true);
        return $decoded is string && \base64_encode($decoded) === $value;
    }

    public function validateBail(): bool {
        return true;
    }

    public function validateBefore(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'before');
        return $this->compareDates($attribute, $value, $parameters, '<');
    }

    public function validateBeforeOrEqual(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'before_or_equal');
        return $this->compareDates($attribute, $value, $parameters, '<=');
    }

    public function validateAfter(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'after');
        return $this->compareDates($attribute, $value, $parameters, '>');
    }

    public function validateAfterOrEqual(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'after_or_equal');
        return $this->compareDates($attribute, $value, $parameters, '>=');
    }

    protected function compareDates(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
        string $operator,
    ): bool {
        if (
            !($value is string) &&
            !($value is num) &&
            !($value is \DateTimeInterface)
        ) return false;
        $format = $this->getDateFormat($attribute);
        if ($format is nonnull)
            return $this->checkDateTimeOrder(
                $format,
                $value,
                $parameters[0],
                $operator,
            );
        $date = $this->getDateTimestamp($parameters[0]) ??
            $this->getDateTimestamp($this->getValue($parameters[0]));
        return
            $this->compare($this->getDateTimestamp($value), $date, $operator);
    }

    protected function getDateFormat(string $attribute): ?string {
        $rule = $this->getRule($attribute, 'DateFormat');
        return $rule is null ? null : ($rule[1][0] ?? null);
    }

    protected function getDateTimestamp(mixed $value): ?int {
        return
            $value is null ? null : self::timestamp($this->getDateTime($value));
    }

    protected function checkDateTimeOrder(
        string $format,
        mixed $first,
        string $second,
        string $operator,
    ): bool {
        $firstDate = $this->getDateTimeWithOptionalFormat($format, $first);
        $format = $this->getDateFormat($second) ?? $format;
        $secondDate = $this->getDateTimeWithOptionalFormat($format, $second);
        if ($secondDate is null) {
            $other = $this->getValue($second);
            if ($other is null) return true;
            $secondDate = $this->getDateTimeWithOptionalFormat($format, $other);
        }
        return $firstDate is nonnull &&
            $secondDate is nonnull &&
            $this->compare(
                self::timestamp($firstDate),
                self::timestamp($secondDate),
                $operator,
            );
    }

    protected function getDateTimeWithOptionalFormat(
        string $format,
        mixed $value,
    ): ?\DateTimeInterface {
        if ($value is string || $value is num) {
            $date = \DateTimeImmutable::createFromFormat(
                '!'.$format,
                (string)$value,
            );
            if ($date is \DateTimeImmutable) return $date;
        }
        return $this->getDateTime($value);
    }

    protected function getDateTime(mixed $value): ?\DateTimeInterface {
        if ($value is \DateTimeInterface) return $value;
        if (!($value is string) && !($value is num)) return null;
        try {
            return new \DateTimeImmutable((string)$value);
        } catch (\Exception $_) {
            return null;
        }
    }

    public function validateAlpha(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string)) return false;
        return ($parameters[0] ?? null) === 'ascii'
            ? Regex\matches($value, re"/\A[a-zA-Z]+\z/u")
            : Regex\matches($value, re"/\A[\pL\pM]+\z/u");
    }

    public function validateAlphaDash(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return ($parameters[0] ?? null) === 'ascii'
            ? Regex\matches($text, re"/\A[a-zA-Z0-9_-]+\z/u")
            : Regex\matches($text, re"/\A[\pL\pM\pN_-]+\z/u");
    }

    public function validateAlphaNum(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return ($parameters[0] ?? null) === 'ascii'
            ? Regex\matches($text, re"/\A[a-zA-Z0-9]+\z/u")
            : Regex\matches($text, re"/\A[\pL\pM\pN]+\z/u");
    }

    public function validateArray(
        string $attribute,
        mixed $value,
        vec<string> $parameters = vec[],
    ): bool {
        if (!self::isArray($value)) return false;
        if (C\is_empty($parameters)) return true;
        return $this->validateArrayKeys($attribute, $value, $parameters);
    }

    public function validateArrayKeys(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'array_keys');
        if (!($value is KeyedContainer<_, _>) || !self::isArray($value))
            return false;
        $allowed = keyset($parameters);
        foreach ($value as $key => $_) {
            if (!C\contains_key($allowed, (string)$key)) return false;
        }
        return true;
    }

    public function validateList(string $attribute, mixed $value): bool {
        return $value is vec<_> ||
            ($value is dict<_, _> && \HH\is_list_like($value));
    }

    public function validateRequiredArrayKeys(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is KeyedContainer<_, _>) || !self::isArray($value))
            return false;
        return C\every(
            $parameters,
            $key ==> \Hacklar\DataPath::key($value, $key)
                |> C\contains_key($value, $$),
        );
    }

    public function validateBetween(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'between');
        return $this->compareSize($attribute, $value, $parameters[0], '>=') &&
            $this->compareSize($attribute, $value, $parameters[1], '<=');
    }

    public function validateBoolean(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if ($value is bool) return true;
        if (($parameters[0] ?? null) === 'strict') return false;
        return $value === 0 || $value === 1 || $value === '0' || $value === '1';
    }

    public function validateConfirmed(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return $this->validateSame(
            $attribute,
            $value,
            vec[$parameters[0] ?? $attribute.'_confirmation'],
        );
    }

    public function validateContains(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is Container<_>) || !self::isArray($value)) return false;
        return C\every(
            $parameters,
            $parameter ==> C\any(
                $value,
                $item ==> \HH\Lib\Legacy_FIXME\eq($parameter, $item),
            ),
        );
    }

    public function validateDoesntContain(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is Container<_>) || !self::isArray($value)) return false;
        foreach ($value as $element) {
            if ($element is \StringishObject) {
                $text = $element->__toString();
            } else if (self::isScalar($element) || $element === null) {
                $text = self::stringify($element);
            } else {
                continue;
            }
            if (C\contains($parameters, $text)) return false;
        }
        return true;
    }

    public function validateDate(string $attribute, mixed $value): bool {
        if ($value is \DateTimeInterface) return true;
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        try {
            if (\strtotime($text) === false) return false;
        } catch (\Exception $_) {
            return false;
        }
        $date = self::dateParts($text);
        if (!($date is KeyedContainer<_, _>)) return false;
        $month = $date['month'] ?? null;
        $day = $date['day'] ?? null;
        $year = $date['year'] ?? null;
        return $month is int &&
            $day is int &&
            $year is int &&
            \checkdate($month, $day, $year);
    }

    public function validateDateFormat(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'date_format');
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        foreach ($parameters as $format) {
            try {
                $date = \DateTimeImmutable::createFromFormat(
                    '!'.$format,
                    $text,
                    new \DateTimeZone('UTC'),
                );
                if (
                    $date is \DateTimeImmutable &&
                    $date->format($format) === $text
                )
                    return true;
            } catch (\Exception $_) {
                return false;
            }
        }
        return false;
    }

    public function validateDateEquals(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'date_equals');
        return $this->compareDates($attribute, $value, $parameters, '=');
    }

    public function validateDecimal(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'decimal');
        if (!$this->validateNumeric($attribute, $value, vec[])) return false;
        $match = Regex\first_match(
            self::stringify($value),
            re"/^[+-]?\d*+\.?+(\d*+)$/",
        );
        if ($match is null) return false;
        $decimals = Str\length($match[1]);
        if (!C\contains_key($parameters, 1))
            return $decimals === (int)$parameters[0];
        return $decimals >= (int)$parameters[0] &&
            $decimals <= (int)$parameters[1];
    }

    public function validateDifferent(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'different');
        foreach ($parameters as $parameter) {
            if (
                $this->hasValue($parameter) &&
                $value === $this->getValue($parameter)
            ) return false;
        }
        return true;
    }

    public function validateDigits(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'digits');
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return !Regex\matches($text, re"/[^0-9]/") &&
            Str\length($text) === (int)$parameters[0];
    }

    public function validateDigitsBetween(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'digits_between');
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        $length = Str\length($text);
        return !Regex\matches($text, re"/[^0-9]/") &&
            $length >= (int)$parameters[0] &&
            $length <= (int)$parameters[1];
    }

    public function validateDistinct(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $strict = C\contains($parameters, 'strict');
        $ignoreCase = C\contains($parameters, 'ignore_case') &&
            $value is string &&
            \mb_check_encoding($value, 'UTF-8');
        $pattern = $ignoreCase
            ? '/^'.(\preg_quote($value as string, '/') as string).'$/iu'
            : null;
        foreach (
            $this->getDistinctValuesToCompare(
                $attribute,
                $value,
                $ignoreCase,
                $strict,
            ) as $key => $other
        ) {
            if ($key === $attribute) continue;
            if ($pattern is nonnull) {
                $equal = (self::isScalar($other) || $other is null) &&
                    \preg_match($pattern, self::stringify($other)) === 1;
            } else {
                $equal = $strict
                    ? $other === $value
                    : \HH\Lib\Legacy_FIXME\eq($other, $value);
            }
            if ($equal) return false;
        }
        return true;
    }

    // The values that might equal $value, found through groups built once
    // per attribute so that distinct is linear rather than quadratic.
    protected function getDistinctValuesToCompare(
        string $attribute,
        mixed $value,
        bool $ignoreCase,
        bool $strict,
    ): dict<string, mixed> {
        $values = $this->getDistinctValues($attribute);
        $mode = $ignoreCase ? 'ignore_case' : ($strict ? 'strict' : 'loose');
        $primary = $this->getPrimaryAttribute($attribute);
        $cached = $this->distinctValueGroups[$primary] ?? dict[];
        $groups = $cached[$mode] ?? $this->groupDistinctValues($values, $mode);
        list($_, $groupsToCompare) =
            $this->getDistinctValueGroups($value, $mode);
        $candidates = dict[];
        foreach ($groupsToCompare as $group) {
            if (
                Str\starts_with($group, 'equal-to:') &&
                !C\contains_key($groups, $group)
            ) {
                $groups[$group] = Dict\take(
                    Dict\filter(
                        $values,
                        $item ==> \HH\Lib\Legacy_FIXME\eq($item, $value),
                    ),
                    2,
                );
            }
            foreach ($groups[$group] ?? dict[] as $key => $other)
                $candidates[$key] = $other;
        }
        $cached[$mode] = $groups;
        $this->distinctValueGroups[$primary] = $cached;
        return $candidates;
    }

    // Laravel's getDistinctValueGroup: the bucket a value falls in when
    // distinct values are compared, "*" for values comparable with any.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getDistinctValueGroup(
        mixed $value,
        bool $ignoreCase,
    ): string {
        if ($ignoreCase) {
            if (!($value is string)) return '*';
            if (!\mb_check_encoding($value, 'UTF-8')) return 'invalid';
            return 's:'.
                \strtr(
                    Str\lowercase(
                        Regex\replace(
                            Str\trim_right($value, "\n"),
                            re'/[^\x00-\x7F]/u',
                            '?',
                        ),
                    ),
                    'iks',
                    '???',
                );
        }
        if ($value is string && !\is_numeric($value)) return 's:'.$value;
        if (
            $value is int ||
            $value is string ||
            ($value is float && \is_finite($value))
        ) {
            $number = (float)$value;
            return 'n:'.($number == 0.0 ? '0' : (string)$number);
        }
        return '*';
    }

    // Groups the values by each group they belong to, keeping two of each
    // identifier: enough to find a duplicate of any value.
    protected function groupDistinctValues(
        dict<string, mixed> $values,
        string $mode,
    ): dict<string, dict<string, mixed>> {
        $groups = dict[];
        $counts = dict[];
        foreach ($values as $key => $value) {
            list($valueGroups, $_) =
                $this->getDistinctValueGroups($value, $mode);
            foreach ($valueGroups as $group => $identifier) {
                $groupCounts = $counts[$group] ?? dict[];
                $count = ($groupCounts[$identifier] ?? 0) + 1;
                $groupCounts[$identifier] = $count;
                $counts[$group] = $groupCounts;
                if ($count <= 2) {
                    $members = $groups[$group] ?? dict[];
                    $members[$key] = $value;
                    $groups[$group] = $members;
                }
            }
        }
        return $groups;
    }

    // The groups $value belongs to (each with an identifier) and the groups
    // that hold the values it might equal.
    protected function getDistinctValueGroups(
        mixed $value,
        string $mode,
    ): (dict<string, string>, vec<string>) {
        switch ($mode) {
            case 'strict':
                return $this->getStrictDistinctValueGroups($value);
            case 'ignore_case':
                return $this->getCaseInsensitiveDistinctValueGroups($value);
            default:
                return $this->getLooseDistinctValueGroups($value);
        }
    }

    protected function getStrictDistinctValueGroups(
        mixed $value,
    ): (dict<string, string>, vec<string>) {
        if ($value is string) {
            $group = 'string:'.$value;
        } else if ($value is int) {
            $group = 'integer:'.(string)$value;
        } else if ($value is float) {
            $group = 'float:'.$this->getDistinctFloatKey($value);
        } else {
            $group = 'value:'.$this->getDistinctValueIdentity($value);
        }
        return tuple(dict[$group => ''], vec[$group]);
    }

    // Values that fold to the same case are candidates; the regex in
    // validateDistinct decides. "\n" groups match the $ anchor's optional
    // trailing newline.
    protected function getCaseInsensitiveDistinctValueGroups(
        mixed $value,
    ): (dict<string, string>, vec<string>) {
        if ($value is nonnull && !self::isScalar($value))
            return tuple(
                dict['any' => $this->getDistinctValueIdentity($value)],
                vec[],
            );
        $value = self::stringify($value);
        if (!\mb_check_encoding($value, 'UTF-8')) return tuple(dict[], vec[]);
        $group =
            'folded:'.\strtr(self::foldCase($value), self::unicode16Foldings());
        return tuple(dict[$group => $value], vec[$group, $group."\n", 'any']);
    }

    // PHP's MB_CASE_FOLD_SIMPLE, which HHVM lacks: lowercasing the
    // uppercase form joins the same case variants (such as ς, σ and Σ).
    private static function foldCase(string $value): string {
        return (string)\mb_strtolower(
            (string)\mb_strtoupper($value, 'UTF-8'),
            'UTF-8',
        );
    }

    // Case foldings added in Unicode 16, which PHP's mbstring knows and
    // HHVM's may not.
    private static function unicode16Foldings(): dict<string, string> {
        $foldings = dict[
            "\u{1C89}" => "\u{1C8A}",
            "\u{1FD3}" => "\u{0390}",
            "\u{1FE3}" => "\u{03B0}",
            "\u{A7CB}" => "\u{0264}",
            "\u{A7CC}" => "\u{A7CD}",
            "\u{A7DA}" => "\u{A7DB}",
            "\u{A7DC}" => "\u{019B}",
            "\u{FB05}" => "\u{FB06}",
        ];
        for ($code = 0x10D50; $code <= 0x10D65; $code++)
            $foldings[self::astralCharacter($code)] =
                self::astralCharacter($code + 0x20);
        return $foldings;
    }

    // The UTF-8 bytes of a code point above U+FFFF (HHVM has no mb_chr).
    private static function astralCharacter(int $code): string {
        return \chr(0xF0 | ($code >> 18)).
            \chr(0x80 | (($code >> 12) & 0x3F)).
            \chr(0x80 | (($code >> 6) & 0x3F)).
            \chr(0x80 | ($code & 0x3F));
    }

    protected function getLooseDistinctValueGroups(
        mixed $value,
    ): (dict<string, string>, vec<string>) {
        if ($value is string && !\is_numeric($value))
            return tuple(
                dict['string:'.$value => ''],
                vec['string:'.$value, 'any'],
            );
        if (
            !($value is int) &&
            !($value is string) &&
            !($value is float && \is_finite($value))
        ) {
            $identity = $this->getDistinctValueIdentity($value);
            return tuple(dict['any' => $identity], vec['equal-to:'.$identity]);
        }
        $float = (float)$value;
        if ($float == 0.0) $float = 0.0;
        if (Math\abs($float) >= 9007199254740992.0)
            return $this->getLargeNumberDistinctValueGroups($value, $float);
        $group = 'number:'.$this->getDistinctFloatKey($float);
        return tuple(dict[$group => ''], vec[$group, 'any']);
    }

    // Numbers past 2^53 lose precision as floats, so ints and integer
    // strings also group by their exact value, as PHP compares them.
    protected function getLargeNumberDistinctValueGroups(
        mixed $value,
        float $float,
    ): (dict<string, string>, vec<string>) {
        $key = $this->getDistinctFloatKey($float);
        $integer = $value is string ? Str\to_int(Str\trim($value)) : null;
        if ($value is int) {
            $type = 'int';
        } else if ($integer is nonnull) {
            $type = 'integer-string';
        } else if (
            $value is string &&
            (
                \is_infinite((float)$value) ||
                Regex\matches($value, re"/^\s*[+-]?\d+\s*\z/")
            )
        ) {
            $type = 'overflowing-string';
        } else {
            $type = 'float';
        }
        if ($type === 'int') {
            $exact = vec['exact:integer:'.(string)$value];
        } else if ($type === 'integer-string') {
            $exact = vec['exact:integer:'.(string)$integer];
        } else if ($type === 'overflowing-string') {
            $exact = vec['exact:string:'.(string)$value];
        } else {
            $exact = vec[];
        }
        switch ($type) {
            case 'int':
                $comparedAsFloats = vec['float', 'overflowing-string'];
                break;
            case 'integer-string':
                $comparedAsFloats = vec['float'];
                break;
            case 'overflowing-string':
                $comparedAsFloats = vec['float', 'int'];
                break;
            default:
                $comparedAsFloats =
                    vec['float', 'int', 'integer-string', 'overflowing-string'];
        }
        $groups = dict[$type.':'.$key => ''];
        foreach ($exact as $group)
            $groups[$group] = '';
        return tuple(
            $groups,
            Vec\concat(
                $exact,
                Vec\map($comparedAsFloats, $compared ==> $compared.':'.$key),
                vec['any'],
            ),
        );
    }

    protected function getDistinctFloatKey(float $float): string {
        if (!\is_finite($float)) return (string)$float;
        return Str\format('%.17g', $float == 0.0 ? 0.0 : $float);
    }

    protected function getDistinctValueIdentity(mixed $value): string {
        if ($value is resource)
            return 'resource:'.(string)\print_r($value, true);
        if ($value is Container<_>)
            return C\is_empty($value) ? 'array:empty' : 'array';
        if (\is_object($value))
            return 'object:'.\spl_object_hash($value as nonnull);
        return \serialize($value);
    }

    protected function getDistinctValues(
        string $attribute,
    ): dict<string, mixed> {
        $attributeName = $this->getPrimaryAttribute($attribute);
        $values = $this->distinctValues[$attributeName] ?? null;
        if ($values is null) {
            $values = $this->extractDistinctValues($attributeName);
            $this->distinctValues[$attributeName] = $values;
        }
        return $values;
    }

    protected function extractDistinctValues(
        string $attribute,
    ): dict<string, mixed> {
        $pattern = Str\split($attribute, '.');
        return Dict\filter_with_key(
            self::dot($this->getData(), ''),
            ($key, $_) ==> self::matchesPattern($pattern, Str\split($key, '.')),
        );
    }

    // Laravel hands the address to egulias/email-validator with one check
    // per parameter (all must pass), or RFCValidation when no parameter
    // names a check. The checks are reimplemented here: rfc and strict
    // accept UTF-8 in both parts, filter is PHP's ASCII filter, and
    // filter_unicode also allows UTF-8 in the local part, as
    // FILTER_FLAG_EMAIL_UNICODE does. HHVM has no Spoofchecker, so spoof
    // applies ICU's highly restrictive script mix check itself; class-name
    // parameters are not resolved.
    public function validateEmail(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if ($value is \StringishObject) $value = $value->__toString();
        if (!($value is string)) return false;
        $checks = Vec\filter(
            Vec\unique($parameters),
            $check ==> C\contains(
                keyset[
                    'rfc',
                    'strict',
                    'dns',
                    'spoof',
                    'filter',
                    'filter_unicode',
                ],
                $check,
            ),
        );
        if (C\is_empty($checks)) $checks = vec['rfc'];
        foreach ($checks as $check) {
            if (!$this->passesEmailCheck($check, $value)) return false;
        }
        return true;
    }

    private function passesEmailCheck(string $check, string $value): bool {
        switch ($check) {
            case 'rfc':
                return self::isRfcEmail($value, false);
            case 'strict':
                return self::isRfcEmail($value, true);
            case 'filter':
                return \filter_var($value, \FILTER_VALIDATE_EMAIL) !== false;
            case 'filter_unicode':
                $at = Str\search_last($value, '@');
                if ($at is null || !\mb_check_encoding($value, 'UTF-8'))
                    return false;
                $local = Regex\replace(
                    Str\slice($value, 0, $at),
                    re"/[^\\x00-\\x7F]/u",
                    'a',
                );
                return \filter_var(
                    $local.Str\slice($value, $at),
                    \FILTER_VALIDATE_EMAIL,
                ) !==
                    false;
            case 'dns':
                $at = Str\search_last($value, '@');
                if ($at is null) return false;
                $domain = Str\slice($value, $at + 1);
                if ($domain === '') return false;
                // egulias' DNSCheckValidation rejects local domains and the
                // reserved top-level names before any lookup.
                $labels = Str\split(Str\trim_right($domain, '.'), '.');
                if (
                    C\count($labels) < 2 ||
                    C\contains(
                        vec[
                            'test',
                            'example',
                            'invalid',
                            'localhost',
                            'local',
                            'intranet',
                            'internal',
                            'private',
                            'corp',
                            'home',
                            'lan',
                        ],
                        Str\lowercase(C\lastx($labels)),
                    )
                ) return false;
                $records = $this->getDnsRecords(
                    $domain.'.',
                    \DNS_MX | \DNS_A | \DNS_AAAA,
                );
                return $records is Container<_> && !C\is_empty($records);
            case 'spoof':
                return self::isSpoofSafeEmail($value);
            default:
                return \mb_check_encoding($value, 'UTF-8');
        }
    }

    // egulias' RFCValidation (strict: NoRFCWarningsValidation) with RFC
    // 6532's UTF-8 extension. The local part is dot-separated atoms and
    // quoted strings with optional (comments); as in egulias, a quote right
    // after a backslash never closes a quoted string. Non-ASCII symbols and
    // control characters (such as emoji) are invalid, as is an address
    // over 254 bytes. Strict mode also rejects what egulias reports as
    // warnings: quoted strings, comments, domain literals, a domain
    // without a dot, and over-long parts.
    private static function isRfcEmail(string $value, bool $strict): bool {
        if (!\mb_check_encoding($value, 'UTF-8')) return false;
        if (Str\length($value) > 254) return false;
        if (\preg_match('/(?=[^\x00-\x7F])[\p{S}\p{C}]/u', $value) === 1)
            return false;
        $at = Str\search_last($value, '@');
        if ($at is null) return false;
        $local = Str\slice($value, 0, $at);
        $domain = Str\slice($value, $at + 1);
        $warned = false;

        $length = Str\length($local);
        $i = 0;
        // 'start' (nothing yet), 'dot', 'atom' or 'quoted'.
        $previous = 'start';
        while ($i < $length) {
            $char = $local[$i];
            if ($char === '(') {
                $end = self::skipEmailComment($local, $i);
                if ($end is null) return false;
                $warned = true;
                $i = $end;
            } else if ($char === '.') {
                if ($previous === 'start' || $previous === 'dot') return false;
                $previous = 'dot';
                $i++;
            } else if ($char === '"') {
                if ($previous === 'atom' || $previous === 'quoted')
                    return false;
                $i++;
                $closed = false;
                while ($i < $length) {
                    $inner = $local[$i];
                    if ($inner === "\r" || $inner === "\n") return false;
                    if ($inner === '"' && $local[$i - 1] !== '\\') {
                        $closed = true;
                        $i++;
                        break;
                    }
                    $i++;
                }
                if (!$closed) return false;
                $warned = true;
                $previous = 'quoted';
            } else if (self::isEmailAtomChar($char)) {
                if ($previous === 'atom' || $previous === 'quoted')
                    return false;
                while ($i < $length && self::isEmailAtomChar($local[$i]))
                    $i++;
                $previous = 'atom';
            } else {
                return false;
            }
        }
        if ($previous === 'start' || $previous === 'dot') return false;

        // A trailing comment on the domain is folding whitespace.
        $comment = Str\search($domain, '(');
        if ($comment is nonnull && !Str\starts_with($domain, '[')) {
            $end = self::skipEmailComment($domain, $comment);
            if ($end !== Str\length($domain)) return false;
            $domain = Str\slice($domain, 0, $comment);
            $warned = true;
        }
        $host =
            re"/^(?:[A-Za-z0-9]|[^\\x00-\\x7F])(?:(?:[A-Za-z0-9-]|[^\\x00-\\x7F])*(?:[A-Za-z0-9]|[^\\x00-\\x7F]))?(?:\.(?:[A-Za-z0-9]|[^\\x00-\\x7F])(?:(?:[A-Za-z0-9-]|[^\\x00-\\x7F])*(?:[A-Za-z0-9]|[^\\x00-\\x7F]))?)*$/u";
        $literal = re"/^\[(?:IPv6:[0-9A-Fa-f:.]+|[0-9.]+)\]$/";
        if (Regex\matches($domain, $host)) {
            foreach (Str\split($domain, '.') as $label) {
                if (\mb_strlen($label, 'UTF-8') > 63) return false;
            }
            if (!Str\contains($domain, '.')) $warned = true;
        } else if (Regex\matches($domain, $literal)) {
            $warned = true;
        } else {
            return false;
        }
        return !$strict ||
            (
                !$warned &&
                Str\length($local) <= 64 &&
                Str\length($domain) <= 253
            );
    }

    // An RFC 5322 atext character; any non-ASCII byte is allowed too.
    private static function isEmailAtomChar(string $char): bool {
        return \ord($char) >= 0x80 ||
            Regex\matches($char, re"/^[A-Za-z0-9!#$%&'*+\/=?^_`{|}~-]$/");
    }

    // The offset after the (possibly nested) comment opening at $start, or
    // null when it is not closed. A backslash escapes the next character.
    private static function skipEmailComment(string $text, int $start): ?int {
        $depth = 0;
        $length = Str\length($text);
        for ($i = $start; $i < $length; $i++) {
            $char = $text[$i];
            if ($char === '\\') {
                $i++;
            } else if ($char === '(') {
                $depth++;
            } else if ($char === ')') {
                $depth--;
                if ($depth === 0) return $i + 1;
            }
        }
        return null;
    }

    // Spoofchecker's restriction level check as Laravel's spoof check uses
    // it (HIGHLY_RESTRICTIVE): the letters come from one script, or from
    // Latin with Han and Japanese kana, Bopomofo or Hangul. Common and
    // inherited characters such as digits, punctuation and emoji count for
    // no script.
    private static function isSpoofSafeEmail(string $value): bool {
        if (!\mb_check_encoding($value, 'UTF-8')) return false;
        $scripts = keyset[];
        foreach (
            vec[
                'Latin',
                'Greek',
                'Cyrillic',
                'Armenian',
                'Hebrew',
                'Arabic',
                'Syriac',
                'Thaana',
                'Devanagari',
                'Bengali',
                'Gurmukhi',
                'Gujarati',
                'Oriya',
                'Tamil',
                'Telugu',
                'Kannada',
                'Malayalam',
                'Sinhala',
                'Thai',
                'Lao',
                'Tibetan',
                'Myanmar',
                'Georgian',
                'Hangul',
                'Ethiopic',
                'Cherokee',
                'Khmer',
                'Mongolian',
                'Hiragana',
                'Katakana',
                'Bopomofo',
                'Han',
            ] as $script
        ) {
            if (\preg_match('/\p{'.$script.'}/u', $value) === 1)
                $scripts[] = $script;
        }
        if (C\count($scripts) <= 1) return true;
        foreach (
            vec[
                keyset['Latin', 'Han', 'Hiragana', 'Katakana'],
                keyset['Latin', 'Han', 'Bopomofo'],
                keyset['Latin', 'Han', 'Hangul'],
            ] as $allowed
        ) {
            if (
                C\every($scripts, $script ==> C\contains_key($allowed, $script))
            )
                return true;
        }
        return false;
    }

    public function validateEncoding(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'encoding');
        $encoding = Str\lowercase($parameters[0]);
        $known = false;
        foreach ((\mb_list_encodings() as Traversable<_>) as $name) {
            if ($name is string && Str\lowercase($name) === $encoding)
                $known = true;
        }
        if (!$known)
            throw new \InvalidArgumentException(
                'Validation rule encoding parameter ['.
                $parameters[0].
                '] is not a valid encoding.',
            );
        if ($value is \Illuminate\Http\UploadedFile) $value = $value->get();
        return $value is string && \mb_check_encoding($value, $parameters[0]);
    }

    public function validateFilled(string $attribute, mixed $value): bool {
        return !$this->hasValue($attribute) ||
            $this->validateRequired($attribute, $value);
    }

    public function validateGt(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return $this->compareSizes($attribute, $value, $parameters, '>', 'Gt');
    }

    public function validateLt(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return $this->compareSizes($attribute, $value, $parameters, '<', 'Lt');
    }

    public function validateGte(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return
            $this->compareSizes($attribute, $value, $parameters, '>=', 'Gte');
    }

    public function validateLte(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return
            $this->compareSizes($attribute, $value, $parameters, '<=', 'Lte');
    }

    private function compareSizes(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
        string $operator,
        string $rule,
    ): bool {
        $this->requireParameterCount(1, $parameters, Str\lowercase($rule));
        $compared = $this->getValue($parameters[0]);
        $this->shouldBeNumeric($attribute, $rule);
        if (
            $compared is null &&
            $this->isNumeric($value) &&
            $this->isNumeric($parameters[0])
        ) {
            return $this->compareSize(
                $attribute,
                $value,
                $parameters[0],
                $operator,
            );
        }
        if ($this->isNumeric($parameters[0])) return false;
        if (
            $this->hasRule($attribute, $this->numericRules) &&
            $this->isNumeric($value) &&
            $this->isNumeric($compared)
        ) {
            return $this->compareNumbers(
                $attribute,
                $this->trim($value),
                $this->trim($compared),
                $operator,
            );
        }
        if (!$this->isSameType($value, $compared)) return false;
        return $this->compare(
            $this->getSize($attribute, $value),
            $this->getSize($attribute, $compared),
            $operator,
        );
    }

    public function validateLowercase(string $attribute, mixed $value): bool {
        return $value is string &&
            (string)\mb_strtolower($value, 'UTF-8') === $value;
    }

    public function validateUppercase(string $attribute, mixed $value): bool {
        return $value is string &&
            (string)\mb_strtoupper($value, 'UTF-8') === $value;
    }

    public function validateHexColor(string $attribute, mixed $value): bool {
        return $value is string &&
            Regex\matches(
                $value,
                re"/^#(?:(?:[0-9a-f]{3}){1,2}|(?:[0-9a-f]{4}){1,2})$/i",
            );
    }

    public function validateIn(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (
            $value is Container<_> &&
            self::isArray($value) &&
            $this->hasRule($attribute, 'Array')
        ) {
            foreach ($value as $element) {
                if (self::isArray($element)) return false;
                if (!C\contains($parameters, self::stringify($element)))
                    return false;
            }
            return true;
        }
        return !self::isArray($value) &&
            C\contains($parameters, self::stringify($value));
    }

    public function validateInArray(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'in_array');
        // Str::is, whose "*" also matches nested keys, as in Laravel.
        foreach (self::dot($this->getData(), '') as $key => $other) {
            if (
                $other === $value &&
                \Illuminate\Support\Str::is($parameters[0], $key)
            ) return true;
        }
        return false;
    }

    public function validateInArrayKeys(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is KeyedContainer<_, _>) || !self::isArray($value))
            return false;
        return C\any(
            $parameters,
            $key ==>
                C\contains_key($value, \Hacklar\DataPath::key($value, $key)),
        );
    }

    public function validateInteger(
        string $attribute,
        mixed $value,
        vec<string> $parameters = vec[],
    ): bool {
        if (($parameters[0] ?? null) === 'strict') return $value is int;
        return \filter_var($value, \FILTER_VALIDATE_INT) !== false;
    }

    public function validateIp(string $attribute, mixed $value): bool {
        return \filter_var($value, \FILTER_VALIDATE_IP) !== false;
    }

    public function validateIpv4(string $attribute, mixed $value): bool {
        return \filter_var($value, \FILTER_VALIDATE_IP, \FILTER_FLAG_IPV4) !==
            false;
    }

    public function validateIpv6(string $attribute, mixed $value): bool {
        return \filter_var($value, \FILTER_VALIDATE_IP, \FILTER_FLAG_IPV6) !==
            false;
    }

    public function validateMacAddress(string $attribute, mixed $value): bool {
        return \filter_var($value, \FILTER_VALIDATE_MAC) !== false;
    }

    public function validateJson(string $attribute, mixed $value): bool {
        // Laravel also reads objects with __toString().
        if ($value is \StringishObject) {
            $text = $value->__toString();
        } else if (!self::isScalar($value)) {
            return false;
        } else {
            $text = self::stringify($value);
        }
        $error = null;
        \json_decode_with_error($text, inout $error);
        return $error is null;
    }

    public function validateFile(string $attribute, mixed $value): bool {
        return $this->isValidFileInstance($value);
    }

    // jpg, jpeg, png, gif, bmp, webp, avif, heic and heif images; svg only
    // with the allow_svg parameter.
    public function validateImage(
        string $attribute,
        mixed $value,
        vec<string> $parameters = vec[],
    ): bool {
        $allowed = vec[
            'jpg',
            'jpeg',
            'png',
            'gif',
            'bmp',
            'webp',
            'avif',
            'heic',
            'heif',
        ];
        if (C\contains($parameters, 'allow_svg')) $allowed[] = 'svg';
        return $this->validateMimes($attribute, $value, $allowed);
    }

    public function validateMimes(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        // Laravel's isValidFileInstance() check.
        if (!($value is \Illuminate\Http\UploadedFile) || !$value->isValid())
            return false;
        if ($this->shouldBlockPhpUpload($value, $parameters)) return false;
        if (C\contains($parameters, 'jpg') || C\contains($parameters, 'jpeg')) {
            $parameters =
                Vec\unique(Vec\concat($parameters, vec['jpg', 'jpeg']));
        }
        $extension = $value->guessExtension();
        return $extension is nonnull && C\contains($parameters, $extension);
    }

    public function validateMimetypes(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        // Laravel's isValidFileInstance() check.
        if (!($value is \Illuminate\Http\UploadedFile) || !$value->isValid())
            return false;
        if ($this->shouldBlockPhpUpload($value, $parameters)) return false;
        $mime = $value->getMimeType();
        return C\contains($parameters, $mime) ||
            C\contains($parameters, Str\split($mime, '/')[0].'/*');
    }

    public function validateExtensions(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        // Laravel's isValidFileInstance() check.
        if (!($value is \Illuminate\Http\UploadedFile) || !$value->isValid())
            return false;
        if ($this->shouldBlockPhpUpload($value, $parameters)) return false;
        return C\contains(
            Vec\map($parameters, $extension ==> Str\lowercase($extension)),
            $value->clientExtension(),
        );
    }

    // Uploads named as PHP scripts fail unless php is explicitly allowed.
    protected function shouldBlockPhpUpload(
        \Illuminate\Http\UploadedFile $value,
        vec<string> $parameters,
    ): bool {
        if (C\contains($parameters, 'php')) return false;
        return C\contains(
            vec['php', 'php3', 'php4', 'php5', 'php7', 'php8', 'phtml', 'phar'],
            Str\trim($value->clientExtension()),
        );
    }

    // Check that the given value is a valid file instance.
    public function isValidFileInstance(mixed $value): bool {
        return $value is \Illuminate\Http\UploadedFile && $value->isValid();
    }

    // width, height, min_width, min_height, max_width, max_height,
    // ratio (as "3/2" or a decimal), min_ratio and max_ratio. SVG images
    // pass only when another rule on the attribute allows SVG.
    public function validateDimensions(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is \Illuminate\Http\UploadedFile)) return false;
        if (
            C\contains(vec['image/svg+xml', 'image/svg'], $value->getMimeType())
        )
            return $this->allowsSvgForDimensions($attribute);
        $dimensions = $value->dimensions();
        if ($dimensions is null) return false;
        $this->requireParameterCount(1, $parameters, 'dimensions');
        list($width, $height) = $dimensions;
        $named = $this->parseNamedParameters($parameters);
        return !(
            $this->failsBasicDimensionChecks($named, $width, $height) ||
            $this->failsRatioCheck($named, $width, $height) ||
            $this->failsMinRatioCheck($named, $width, $height) ||
            $this->failsMaxRatioCheck($named, $width, $height)
        );
    }

    protected function allowsSvgForDimensions(string $attribute): bool {
        if (
            C\contains(
                $this->getRule($attribute, 'Image')[1] ?? vec[],
                'allow_svg',
            )
        )
            return true;
        $mimes = Vec\map(
            $this->getRule($attribute, 'Mimes')[1] ?? vec[],
            $mime ==> Str\lowercase($mime),
        );
        if (C\contains($mimes, 'svg')) return true;
        $mimetypes = Vec\map(
            $this->getRule($attribute, 'Mimetypes')[1] ?? vec[],
            $mimetype ==> Str\lowercase($mimetype),
        );
        return C\contains($mimetypes, 'image/svg+xml') ||
            C\contains($mimetypes, 'image/svg');
    }

    // PHP compares the configured strings with the integer sizes
    // numerically.
    protected function failsBasicDimensionChecks(
        dict<string, ?string> $parameters,
        int $width,
        int $height,
    ): bool {
        $limit = (string $key, (function(float): bool) $test) ==> {
            $configured = $parameters[$key] ?? null;
            return $configured is nonnull && $test((float)$configured);
        };
        return $limit('width', (float $w) ==> $w !== (float)$width) ||
            $limit('min_width', (float $w) ==> $w > $width) ||
            $limit('max_width', (float $w) ==> $w < $width) ||
            $limit('height', (float $h) ==> $h !== (float)$height) ||
            $limit('min_height', (float $h) ==> $h > $height) ||
            $limit('max_height', (float $h) ==> $h < $height);
    }

    protected function failsRatioCheck(
        dict<string, ?string> $parameters,
        int $width,
        int $height,
    ): bool {
        $ratio = $parameters['ratio'] ?? null;
        if ($ratio is null) return false;
        return Math\abs(self::ratioValue($ratio) - $width / $height) >
            self::ratioPrecision($width, $height);
    }

    private function failsMinRatioCheck(
        dict<string, ?string> $parameters,
        int $width,
        int $height,
    ): bool {
        $ratio = $parameters['min_ratio'] ?? null;
        if ($ratio is null) return false;
        return self::ratioValue($ratio) - $width / $height >
            self::ratioPrecision($width, $height);
    }

    private function failsMaxRatioCheck(
        dict<string, ?string> $parameters,
        int $width,
        int $height,
    ): bool {
        $ratio = $parameters['max_ratio'] ?? null;
        if ($ratio is null) return false;
        return $width / $height - self::ratioValue($ratio) >
            self::ratioPrecision($width, $height);
    }

    private static function ratioPrecision(int $width, int $height): float {
        return 1.0 / (Math\maxva(($width + $height) / 2, $height) + 1);
    }

    // PHP's sscanf($ratio, '%f/%d') with zero parts replaced by 1, as
    // Laravel's array_filter and array_replace do.
    private static function ratioValue(string $ratio): float {
        $match = Regex\first_match(
            $ratio,
            re"/^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)(?:\/\s*([+-]?\d+))?/",
        );
        $numerator = $match is null ? 0.0 : (float)$match[1];
        $denominator = (int)($match[2] ?? 0);
        if ($numerator == 0.0) $numerator = 1.0;
        if ($denominator === 0) $denominator = 1;
        return $numerator / $denominator;
    }

    public function validateMax(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'max');
        return $this->compareSize($attribute, $value, $parameters[0], '<=');
    }

    public function validateMaxDigits(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'max_digits');
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return !Regex\matches($text, re"/[^0-9]/") &&
            Str\length($text) <= (int)$parameters[0];
    }

    public function validateMin(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'min');
        return $this->compareSize($attribute, $value, $parameters[0], '>=');
    }

    public function validateMinDigits(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'min_digits');
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return !Regex\matches($text, re"/[^0-9]/") &&
            Str\length($text) >= (int)$parameters[0];
    }

    public function validateMissing(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        return !$this->hasValue($attribute);
    }

    public function validateMissingIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'missing_if');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateMissing($attribute, $value, $parameters);
        return true;
    }

    public function validateMissingUnless(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'missing_unless');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (!self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateMissing($attribute, $value, $parameters);
        return true;
    }

    public function validateMissingWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'missing_with');
        if (C\any($parameters, $key ==> $this->hasValue($key)))
            return $this->validateMissing($attribute, $value, $parameters);
        return true;
    }

    public function validateMissingWithAll(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'missing_with_all');
        if (C\every($parameters, $key ==> $this->hasValue($key)))
            return $this->validateMissing($attribute, $value, $parameters);
        return true;
    }

    public function validateMultipleOf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'multiple_of');
        if (
            !$this->validateNumeric($attribute, $value, vec[]) ||
            !$this->validateNumeric($attribute, $parameters[0], vec[])
        ) return false;
        try {
            $numerator = $this->numberFrom($this->trim($value), $attribute);
        } catch (\Illuminate\Support\Exceptions\MathException $_) {
            return false;
        }
        $denominator = $this->numberFrom($this->trim($parameters[0]));
        if ($numerator is null || $denominator is null) return false;
        if ($numerator == 0 && $denominator == 0) return false;
        if ($numerator == 0) return true;
        if ($denominator == 0) return false;
        $quotient = (float)$numerator / (float)$denominator;
        return Math\abs($quotient - Math\round($quotient)) < 1e-9;
    }

    public function validateNullable(): bool {
        return true;
    }

    public function validateNotIn(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $elements = $value is Container<_> && self::isArray($value)
            ? vec($value)
            : vec[$value];
        foreach ($elements as $element) {
            if ($this->valueMatchesAnyParameter($element, $parameters))
                return false;
        }
        return true;
    }

    protected function valueMatchesAnyParameter(
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (self::isArray($value)) return false;
        $text = self::stringify($value);
        foreach ($parameters as $parameter) {
            if (
                $text === $parameter ||
                self::numericStringsEqual($text, $parameter)
            ) return true;
        }
        return false;
    }

    // PHP 8's == on two numeric strings: leading and trailing whitespace
    // is allowed, integer strings compare exactly as integers (so large
    // integers are not rounded through floats), others as floats.
    private static function numericStringsEqual(string $a, string $b): bool {
        $a = Str\trim($a, " \t\n\r\v\f");
        $b = Str\trim($b, " \t\n\r\v\f");
        if (!\is_numeric($a) || !\is_numeric($b)) return false;
        $integer = re"/^([+-]?)0*([0-9]+)$/";
        $ia = Regex\first_match($a, $integer);
        $ib = Regex\first_match($b, $integer);
        if ($ia is nonnull && $ib is nonnull) {
            $sa = $ia[1] === '-' && $ia[2] !== '0' ? '-' : '';
            $sb = $ib[1] === '-' && $ib[2] !== '0' ? '-' : '';
            return $sa.$ia[2] === $sb.$ib[2];
        }
        return (float)$a === (float)$b;
    }

    public function validateNumeric(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (($parameters[0] ?? null) === 'strict' && $value is string)
            return false;
        return $this->isNumeric($value);
    }

    public function validatePresent(string $attribute, mixed $value): bool {
        return $this->hasValue($attribute);
    }

    public function validatePresentIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'present_if');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return $this->validatePresent($attribute, $value);
        return true;
    }

    public function validatePresentUnless(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'present_unless');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (!self::inValues($other, $values, $other is bool || $other is null))
            return $this->validatePresent($attribute, $value);
        return true;
    }

    public function validatePresentWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'present_with');
        if (C\any($parameters, $key ==> $this->hasValue($key)))
            return $this->validatePresent($attribute, $value);
        return true;
    }

    public function validatePresentWithAll(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'present_with_all');
        if (C\every($parameters, $key ==> $this->hasValue($key)))
            return $this->validatePresent($attribute, $value);
        return true;
    }

    public function validateRegex(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $this->requireParameterCount(1, $parameters, 'regex');
        return \preg_match($parameters[0], (string)$value) > 0;
    }

    public function validateNotRegex(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $this->requireParameterCount(1, $parameters, 'not_regex');
        return \preg_match($parameters[0], (string)$value) === 0;
    }

    public function validateRequired(string $attribute, mixed $value): bool {
        if ($value is null) return false;
        if ($value is string) return Str\trim($value) !== '';
        if ($value is Container<_>) return !C\is_empty($value);
        if ($value is \Countable) return $value->count() > 0;
        // Laravel's File check: a file without a path is empty.
        if ($value is \Illuminate\Http\UploadedFile)
            return $value->path() !== '';
        return true;
    }

    public function validateRequiredIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'required_if');
        if (!$this->hasValue($parameters[0])) return true;
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateRequiredIfAccepted(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'required_if_accepted');
        if (
            $this->validateAccepted(
                $parameters[0],
                $this->getValue($parameters[0]),
            )
        ) return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateRequiredIfDeclined(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'required_if_declined');
        if (
            $this->validateDeclined(
                $parameters[0],
                $this->getValue($parameters[0]),
            )
        ) return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateProhibited(string $attribute, mixed $value): bool {
        return !$this->validateRequired($attribute, $value);
    }

    public function validateProhibitedIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'prohibited_if');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (self::inValues($other, $values, $other is bool || $other is null))
            return !$this->validateRequired($attribute, $value);
        return true;
    }

    public function validateProhibitedIfAccepted(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'prohibited_if_accepted');
        if (
            $this->validateAccepted(
                $parameters[0],
                $this->getValue($parameters[0]),
            )
        ) return $this->validateProhibited($attribute, $value);
        return true;
    }

    public function validateProhibitedIfDeclined(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'prohibited_if_declined');
        if (
            $this->validateDeclined(
                $parameters[0],
                $this->getValue($parameters[0]),
            )
        ) return $this->validateProhibited($attribute, $value);
        return true;
    }

    public function validateProhibitedUnless(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'prohibited_unless');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (!self::inValues($other, $values, $other is bool || $other is null))
            return !$this->validateRequired($attribute, $value);
        return true;
    }

    public function validateProhibits(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if ($this->validateRequired($attribute, $value)) {
            foreach ($parameters as $parameter) {
                if (
                    $this->validateRequired(
                        $parameter,
                        $this->getValue($parameter),
                    )
                ) return false;
            }
        }
        return true;
    }

    public function validateExclude(): bool {
        return false;
    }

    public function validateExcludeIf(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'exclude_if');
        if (!$this->hasValue($parameters[0])) return true;
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        return
            !self::inValues($other, $values, $other is bool || $other is null);
    }

    public function validateExcludeUnless(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'exclude_unless');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        return
            self::inValues($other, $values, $other is bool || $other is null);
    }

    public function validateRequiredUnless(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(2, $parameters, 'required_unless');
        list($values, $other) =
            $this->parseDependentRuleParameters($parameters);
        if (!self::inValues($other, $values, $other is bool || $other is null))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateExcludeWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'exclude_with');
        return !$this->hasValue($parameters[0]);
    }

    public function validateExcludeWithout(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'exclude_without');
        return !$this->anyFailingRequired($parameters);
    }

    // The other field's value, and the listed values converted the way the
    // other field compares: "true"/"false" become booleans when the field is
    // boolean, and "null" becomes null when the field is null.
    public function parseDependentRuleParameters(
        vec<string> $parameters,
    ): (vec<mixed>, mixed) {
        $other = $this->getValue($parameters[0]);
        $values = Vec\slice($parameters, 1);
        $converted = vec[];
        foreach ($values as $value)
            $converted[] = $value;
        if ($this->shouldConvertToBoolean($parameters[0]) || $other is bool)
            $converted = $this->convertValuesToBoolean($converted);
        if ($other is null) $converted = $this->convertValuesToNull($converted);
        return tuple($converted, $other);
    }

    protected function shouldConvertToBoolean(string $parameter): bool {
        return $this->hasRule($parameter, 'Boolean');
    }

    protected function convertValuesToBoolean(vec<mixed> $values): vec<mixed> {
        return Vec\map(
            $values,
            $value ==> $value === 'true'
                ? true
                : ($value === 'false' ? false : $value),
        );
    }

    protected function convertValuesToNull(vec<mixed> $values): vec<mixed> {
        return Vec\map(
            $values,
            $value ==> $value is string && Str\lowercase($value) === 'null'
                ? null
                : $value,
        );
    }

    public function validateRequiredWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!$this->allFailingRequired($parameters))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateRequiredWithAll(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!$this->anyFailingRequired($parameters))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateRequiredWithout(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if ($this->anyFailingRequired($parameters))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    public function validateRequiredWithoutAll(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if ($this->allFailingRequired($parameters))
            return $this->validateRequired($attribute, $value);
        return true;
    }

    protected function anyFailingRequired(vec<string> $attributes): bool {
        return C\any(
            $attributes,
            $key ==> !$this->validateRequired($key, $this->getValue($key)),
        );
    }

    protected function allFailingRequired(vec<string> $attributes): bool {
        return C\every(
            $attributes,
            $key ==> !$this->validateRequired($key, $this->getValue($key)),
        );
    }

    public function validateSame(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'same');
        return $value === $this->getValue($parameters[0]);
    }

    public function validateSize(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        $this->requireParameterCount(1, $parameters, 'size');
        return $this->compareSize($attribute, $value, $parameters[0], '=');
    }

    public function validateSometimes(): bool {
        return true;
    }

    public function validateStartsWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return C\any(
            $parameters,
            $prefix ==> $prefix !== '' && Str\starts_with($text, $prefix),
        );
    }

    public function validateDoesntStartWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        return !$this->validateStartsWith($attribute, $value, $parameters);
    }

    public function validateEndsWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        $text = (string)$value;
        return C\any(
            $parameters,
            $suffix ==> $suffix !== '' && Str\ends_with($text, $suffix),
        );
    }

    public function validateDoesntEndWith(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string) && !($value is num)) return false;
        return !$this->validateEndsWith($attribute, $value, $parameters);
    }

    public function validateString(string $attribute, mixed $value): bool {
        return $value is string;
    }

    public function validateTimezone(
        string $attribute,
        mixed $value,
        vec<string> $parameters = vec[],
    ): bool {
        if (!($value is string)) return false;
        $group = Str\uppercase($parameters[0] ?? 'ALL');
        $what = self::timezoneGroups()[$group] ?? null;
        if ($what is null)
            throw new \InvalidArgumentException(
                'Unknown timezone group ['.$group.'].',
            );
        $country = $parameters[1] ?? null;
        $list = $country is null
            ? \timezone_identifiers_list($what)
            : \timezone_identifiers_list($what, Str\uppercase($country));
        return $list is Traversable<_> && C\contains($list, $value);
    }

    private static function timezoneGroups(): dict<string, int> {
        return dict[
            'AFRICA' => \DateTimeZone::AFRICA,
            'AMERICA' => \DateTimeZone::AMERICA,
            'ANTARCTICA' => \DateTimeZone::ANTARCTICA,
            'ARCTIC' => \DateTimeZone::ARCTIC,
            'ASIA' => \DateTimeZone::ASIA,
            'ATLANTIC' => \DateTimeZone::ATLANTIC,
            'AUSTRALIA' => \DateTimeZone::AUSTRALIA,
            'EUROPE' => \DateTimeZone::EUROPE,
            'INDIAN' => \DateTimeZone::INDIAN,
            'PACIFIC' => \DateTimeZone::PACIFIC,
            'UTC' => \DateTimeZone::UTC,
            'ALL' => \DateTimeZone::ALL,
            'ALL_WITH_BC' => \DateTimeZone::ALL_WITH_BC,
            'PER_COUNTRY' => \DateTimeZone::PER_COUNTRY,
        ];
    }

    // Laravel's Str::isUrl: the default protocols, or the given ones.
    public function validateUrl(
        string $attribute,
        mixed $value,
        vec<string> $parameters = vec[],
    ): bool {
        return \Illuminate\Support\Str::isUrl($value, $parameters);
    }

    public function validateUlid(string $attribute, mixed $value): bool {
        return $value is string &&
            Regex\matches(
                $value,
                re"/^[0-7][0-9A-HJKMNP-TV-Za-hjkmnp-tv-z]{25}$/",
            );
    }

    public function validateUuid(
        string $attribute,
        mixed $value,
        vec<string> $parameters,
    ): bool {
        if (!($value is string)) return false;
        $match = Regex\first_match(
            $value,
            re"/^[\da-fA-F]{8}-[\da-fA-F]{4}-([\da-fA-F])[\da-fA-F]{3}-[\da-fA-F]{4}-[\da-fA-F]{12}$/D",
        );
        if ($match is null) return false;
        if (C\count($parameters) !== 1) return true;
        $version = $parameters[0];
        if ($version === 'max')
            return Str\lowercase($value) ===
                'ffffffff-ffff-ffff-ffff-ffffffffffff';
        if ((int)$version === 0)
            return $value === '00000000-0000-0000-0000-000000000000';
        return Str\lowercase($match[1]) === \dechex((int)$version);
    }

    // The size the size rules compare: the number for numeric attributes,
    // the item count for lists and maps, otherwise the character count.
    protected function getSize(string $attribute, mixed $value): ?num {
        if (
            $this->isNumeric($value) &&
            $this->hasRule($attribute, $this->numericRules)
        ) return $this->numberFrom($this->trim($value), $attribute);
        if ($value is Container<_>) return C\count($value);
        if ($value is \Illuminate\Http\UploadedFile)
            return $value->getSize() / 1024;
        if ($value is null) return 0;
        if (!self::isScalar($value)) return null;
        return Str\length(self::stringify($value)) === 0
            ? 0
            : (int)\mb_strlen(self::stringify($value), 'UTF-8');
    }

    // BigNumber::of($this->getSize(...)) compared with a trimmed
    // parameter, as Laravel's size rules do, so long decimals compare
    // exactly; a size or parameter that is not a number fails.
    private function compareSize(
        string $attribute,
        mixed $value,
        string $parameter,
        string $operator,
    ): bool {
        if (
            $this->isNumeric($value) &&
            $this->hasRule($attribute, $this->numericRules)
        ) {
            try {
                $size = $this->ensureExponentWithinAllowedRange(
                    $attribute,
                    $this->trim($value),
                );
            } catch (\Illuminate\Support\Exceptions\MathException $_) {
                return false;
            }
        } else {
            $number = $this->getSize($attribute, $value);
            if ($number is null) return false;
            $size = (string)$number;
        }
        $order =
            \HackCompat\Math\BigNumber::compare($size, $this->trim($parameter));
        return $order is nonnull && self::ordered($order, $operator);
    }

    // Two numeric attribute values compared exactly, after Laravel's
    // exponent range check; a check that fails fails the rule.
    private function compareNumbers(
        string $attribute,
        string $first,
        string $second,
        string $operator,
    ): bool {
        try {
            $order = \HackCompat\Math\BigNumber::compare(
                $this->ensureExponentWithinAllowedRange($attribute, $first),
                $this->ensureExponentWithinAllowedRange($attribute, $second),
            );
        } catch (\Illuminate\Support\Exceptions\MathException $_) {
            return false;
        }
        return $order is nonnull && self::ordered($order, $operator);
    }

    private static function ordered(int $order, string $operator): bool {
        switch ($operator) {
            case '<':
                return $order < 0;
            case '>':
                return $order > 0;
            case '<=':
                return $order <= 0;
            case '>=':
                return $order >= 0;
            case '=':
                return $order === 0;
            default:
                throw new \InvalidArgumentException();
        }
    }

    protected function compare(
        ?num $first,
        ?num $second,
        string $operator,
    ): bool {
        if ($first is null || $second is null) return false;
        switch ($operator) {
            case '<':
                return $first < $second;
            case '>':
                return $first > $second;
            case '<=':
                return $first <= $second;
            case '>=':
                return $first >= $second;
            case '=':
                return (float)$first === (float)$second;
            default:
                throw new \InvalidArgumentException();
        }
    }

    public function parseNamedParameters(
        vec<string> $parameters,
    ): dict<string, ?string> {
        $result = dict[];
        foreach ($parameters as $item) {
            $parts = Str\split($item, '=', 2);
            $result[$parts[0]] = $parts[1] ?? null;
        }
        return $result;
    }

    public function requireParameterCount(
        int $count,
        vec<string> $parameters,
        string $rule,
    ): void {
        if (C\count($parameters) < $count)
            throw new \InvalidArgumentException(
                'Validation rule '.
                $rule.
                ' requires at least '.
                (string)$count.
                ' parameters.',
            );
    }

    protected function isSameType(mixed $first, mixed $second): bool {
        return self::typeName($first) === self::typeName($second);
    }

    private static function typeName(mixed $value): string {
        if ($value is null) return 'NULL';
        if ($value is bool) return 'boolean';
        if ($value is int) return 'integer';
        if ($value is float) return 'double';
        if ($value is string) return 'string';
        if ($value is Container<_>) return 'array';
        return 'object';
    }

    protected function shouldBeNumeric(string $attribute, string $rule): void {
        if ($this->isNumeric($this->getValue($attribute)))
            $this->numericRules[] = $rule;
    }

    protected function trim(mixed $value): string {
        return $value is string ? Str\trim($value) : self::stringify($value);
    }

    // PHP 8's is_numeric, which HHVM's predates: trailing whitespace is
    // allowed, as leading whitespace is. Laravel also refuses vertical tab
    // and form feed.
    protected function isNumeric(mixed $value): bool {
        if ($value is num) return true;
        if (!($value is string)) return false;
        return \is_numeric(Str\trim_right($value, " \t\n\r")) &&
            Str\search($value, "\x0B") is null &&
            Str\search($value, "\x0C") is null;
    }

    protected function ensureExponentWithinAllowedRange(
        string $attribute,
        string $value,
    ): string {
        if (!\is_numeric($value) || Str\search_ci($value, 'e') is null)
            return $value;
        $position = Str\search_ci($value, 'e') as int;
        $scale = (int)Str\slice($value, $position + 1);
        $check = $this->ensureExponentWithinAllowedRangeUsing;
        $within = $check is null
            ? $scale <= 1000 && $scale >= -1000
            : $check($scale, $attribute, $value);
        if (!$within)
            throw new \Illuminate\Support\Exceptions\MathException(
                'Scientific notation exponent outside of allowed range.',
            );
        return $value;
    }

    // A numeric parameter or trimmed value as a number, or null when it is
    // not numeric.
    private function numberFrom(
        string $value,
        ?string $attribute = null,
    ): ?num {
        $value = Str\trim($value);
        if (!$this->isNumeric($value)) return null;
        if ($attribute is nonnull)
            $value =
                $this->ensureExponentWithinAllowedRange($attribute, $value);
        $int = Str\to_int($value);
        return $int ?? (float)$value;
    }

    private static function dateParts(string $value): mixed {
        return \date_parse($value);
    }

    private static function timestamp(?\DateTimeInterface $date): ?int {
        return $date is null ? null : (int)$date->getTimestamp();
    }

    private static function inValues(
        mixed $needle,
        vec<mixed> $values,
        bool $strict,
    ): bool {
        return C\any(
            $values,
            $value ==> $strict
                ? $value === $needle
                : \HH\Lib\Legacy_FIXME\eq($value, $needle),
        );
    }

    private static function isArray(mixed $value): bool {
        return $value is vec<_> || $value is dict<_, _> || $value is keyset<_>;
    }

    private static function isScalar(mixed $value): bool {
        return $value is string || $value is num || $value is bool;
    }

    private static function stringify(mixed $value): string {
        if ($value is string) return $value;
        if ($value is int) return (string)$value;
        if ($value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '';
        return '';
    }

    // The leaves of nested data with dot-joined keys, as Arr::dot.
    private static function dot(
        KeyedContainer<arraykey, mixed> $data,
        string $prefix,
    ): dict<string, mixed> {
        $result = dict[];
        foreach ($data as $key => $value) {
            $path = $prefix.(string)$key;
            if (
                ($value is vec<_> || $value is dict<_, _>) &&
                !C\is_empty($value)
            ) {
                foreach (self::dot($value, $path.'.') as $k => $v)
                    $result[$k] = $v;
            } else {
                $result[$path] = $value;
            }
        }
        return $result;
    }

    private static function matchesPattern(
        vec<string> $pattern,
        vec<string> $segments,
    ): bool {
        if (C\count($pattern) !== C\count($segments)) return false;
        foreach ($pattern as $index => $part) {
            if ($part !== '*' && $part !== $segments[$index]) return false;
        }
        return true;
    }
}
