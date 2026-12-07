namespace HackCompat\Validation;

use namespace HH\Lib\Vec;

case type DependentValue = int | float | string | bool | null;

// Laravel's named validation rules as typed values, the way the Laravel Go
// `rule` package offers them: Rules::required(), Rules::max(255),
// Rules::requiredIf('role', vec['admin']). Each is a Check that runs the
// matching Validator::validateX method, so messages, hasRule() and the
// implicit and dependent rule behavior match the PHP string rules
// ("required", "max:255", "required_if:role,admin").
final abstract class Rules {
    public static function accepted(): Check {
        return new Check(
            'Accepted',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateAccepted($a, $x),
        );
    }

    public static function acceptedIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'AcceptedIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateAcceptedIf($a, $x, $p),
        );
    }

    public static function activeUrl(): Check {
        return new Check(
            'ActiveUrl',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateActiveUrl($a, $x),
        );
    }

    public static function after(string $dateOrField): Check {
        return new Check(
            'After',
            vec[$dateOrField],
            ($v, $a, $x, $p) ==> $v->validateAfter($a, $x, $p),
        );
    }

    public static function afterOrEqual(string $dateOrField): Check {
        return new Check(
            'AfterOrEqual',
            vec[$dateOrField],
            ($v, $a, $x, $p) ==> $v->validateAfterOrEqual($a, $x, $p),
        );
    }

    public static function alpha(bool $ascii = false): Check {
        return new Check(
            'Alpha',
            $ascii ? vec['ascii'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateAlpha($a, $x, $p),
        );
    }

    public static function alphaDash(bool $ascii = false): Check {
        return new Check(
            'AlphaDash',
            $ascii ? vec['ascii'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateAlphaDash($a, $x, $p),
        );
    }

    public static function alphaNum(bool $ascii = false): Check {
        return new Check(
            'AlphaNum',
            $ascii ? vec['ascii'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateAlphaNum($a, $x, $p),
        );
    }

    public static function array(vec<string> $keys = vec[]): Check {
        return new Check(
            'Array',
            $keys,
            ($v, $a, $x, $p) ==> $v->validateArray($a, $x, $p),
        );
    }

    public static function arrayKeys(vec<string> $keys): Check {
        return new Check(
            'ArrayKeys',
            $keys,
            ($v, $a, $x, $p) ==> $v->validateArrayKeys($a, $x, $p),
        );
    }

    public static function ascii(): Check {
        return new Check(
            'Ascii',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateAscii($a, $x),
        );
    }

    public static function bail(): Check {
        return
            new Check('Bail', vec[], ($v, $_, $_, $_) ==> $v->validateBail());
    }

    public static function base64(): Check {
        return new Check(
            'Base64',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateBase64($a, $x),
        );
    }

    public static function before(string $dateOrField): Check {
        return new Check(
            'Before',
            vec[$dateOrField],
            ($v, $a, $x, $p) ==> $v->validateBefore($a, $x, $p),
        );
    }

    public static function beforeOrEqual(string $dateOrField): Check {
        return new Check(
            'BeforeOrEqual',
            vec[$dateOrField],
            ($v, $a, $x, $p) ==> $v->validateBeforeOrEqual($a, $x, $p),
        );
    }

    public static function between(num $min, num $max): Check {
        return new Check(
            'Between',
            vec[(string)$min, (string)$max],
            ($v, $a, $x, $p) ==> $v->validateBetween($a, $x, $p),
        );
    }

    public static function boolean(bool $strict = false): Check {
        return new Check(
            'Boolean',
            $strict ? vec['strict'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateBoolean($a, $x, $p),
        );
    }

    public static function confirmed(?string $field = null): Check {
        return new Check(
            'Confirmed',
            $field is null ? vec[] : vec[$field],
            ($v, $a, $x, $p) ==> $v->validateConfirmed($a, $x, $p),
        );
    }

    public static function contains(vec<arraykey> $values): Check {
        return new Check(
            'Contains',
            self::strings($values),
            ($v, $a, $x, $p) ==> $v->validateContains($a, $x, $p),
        );
    }

    public static function date(): Check {
        return new Check(
            'Date',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateDate($a, $x),
        );
    }

    public static function dateEquals(string $dateOrField): Check {
        return new Check(
            'DateEquals',
            vec[$dateOrField],
            ($v, $a, $x, $p) ==> $v->validateDateEquals($a, $x, $p),
        );
    }

    public static function dateFormat(string ...$formats): Check {
        return new Check(
            'DateFormat',
            vec($formats),
            ($v, $a, $x, $p) ==> $v->validateDateFormat($a, $x, $p),
        );
    }

    public static function decimal(int $min, ?int $max = null): Check {
        return new Check(
            'Decimal',
            $max is null ? vec[(string)$min] : vec[(string)$min, (string)$max],
            ($v, $a, $x, $p) ==> $v->validateDecimal($a, $x, $p),
        );
    }

    public static function declined(): Check {
        return new Check(
            'Declined',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateDeclined($a, $x),
        );
    }

    public static function declinedIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'DeclinedIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateDeclinedIf($a, $x, $p),
        );
    }

    public static function different(string ...$fields): Check {
        return new Check(
            'Different',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateDifferent($a, $x, $p),
        );
    }

    public static function digits(int $length): Check {
        return new Check(
            'Digits',
            vec[(string)$length],
            ($v, $a, $x, $p) ==> $v->validateDigits($a, $x, $p),
        );
    }

    public static function digitsBetween(int $min, int $max): Check {
        return new Check(
            'DigitsBetween',
            vec[(string)$min, (string)$max],
            ($v, $a, $x, $p) ==> $v->validateDigitsBetween($a, $x, $p),
        );
    }

    public static function distinct(
        bool $strict = false,
        bool $ignoreCase = false,
    ): Check {
        return new Check(
            'Distinct',
            Vec\concat(
                $strict ? vec['strict'] : vec[],
                $ignoreCase ? vec['ignore_case'] : vec[],
            ),
            ($v, $a, $x, $p) ==> $v->validateDistinct($a, $x, $p),
        );
    }

    public static function doesntContain(vec<arraykey> $values): Check {
        return new Check(
            'DoesntContain',
            self::strings($values),
            ($v, $a, $x, $p) ==> $v->validateDoesntContain($a, $x, $p),
        );
    }

    public static function doesntEndWith(string ...$suffixes): Check {
        return new Check(
            'DoesntEndWith',
            vec($suffixes),
            ($v, $a, $x, $p) ==> $v->validateDoesntEndWith($a, $x, $p),
        );
    }

    public static function doesntStartWith(string ...$prefixes): Check {
        return new Check(
            'DoesntStartWith',
            vec($prefixes),
            ($v, $a, $x, $p) ==> $v->validateDoesntStartWith($a, $x, $p),
        );
    }

    public static function email(string ...$validations): Check {
        return new Check(
            'Email',
            vec($validations),
            ($v, $a, $x, $p) ==> $v->validateEmail($a, $x, $p),
        );
    }

    public static function encoding(string $encoding): Check {
        return new Check(
            'Encoding',
            vec[$encoding],
            ($v, $a, $x, $p) ==> $v->validateEncoding($a, $x, $p),
        );
    }

    public static function endsWith(string ...$suffixes): Check {
        return new Check(
            'EndsWith',
            vec($suffixes),
            ($v, $a, $x, $p) ==> $v->validateEndsWith($a, $x, $p),
        );
    }

    public static function exclude(): Check {
        return new Check(
            'Exclude',
            vec[],
            ($v, $_, $_, $_) ==> $v->validateExclude(),
        );
    }

    public static function excludeIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'ExcludeIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateExcludeIf($a, $x, $p),
        );
    }

    public static function excludeUnless(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'ExcludeUnless',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateExcludeUnless($a, $x, $p),
        );
    }

    public static function excludeWith(string $field): Check {
        return new Check(
            'ExcludeWith',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateExcludeWith($a, $x, $p),
        );
    }

    public static function excludeWithout(string $field): Check {
        return new Check(
            'ExcludeWithout',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateExcludeWithout($a, $x, $p),
        );
    }

    public static function filled(): Check {
        return new Check(
            'Filled',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateFilled($a, $x),
        );
    }

    public static function gt(arraykey $fieldOrValue): Check {
        return new Check(
            'Gt',
            vec[(string)$fieldOrValue],
            ($v, $a, $x, $p) ==> $v->validateGt($a, $x, $p),
        );
    }

    public static function gte(arraykey $fieldOrValue): Check {
        return new Check(
            'Gte',
            vec[(string)$fieldOrValue],
            ($v, $a, $x, $p) ==> $v->validateGte($a, $x, $p),
        );
    }

    public static function hexColor(): Check {
        return new Check(
            'HexColor',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateHexColor($a, $x),
        );
    }

    public static function file(): Check {
        return new Check(
            'File',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateFile($a, $x),
        );
    }

    public static function image(bool $allowSvg = false): Check {
        return new Check(
            'Image',
            $allowSvg ? vec['allow_svg'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateImage($a, $x, $p),
        );
    }

    public static function mimes(string ...$extensions): Check {
        return new Check(
            'Mimes',
            vec($extensions),
            ($v, $a, $x, $p) ==> $v->validateMimes($a, $x, $p),
        );
    }

    public static function mimetypes(string ...$types): Check {
        return new Check(
            'Mimetypes',
            vec($types),
            ($v, $a, $x, $p) ==> $v->validateMimetypes($a, $x, $p),
        );
    }

    public static function extensions(string ...$extensions): Check {
        return new Check(
            'Extensions',
            vec($extensions),
            ($v, $a, $x, $p) ==> $v->validateExtensions($a, $x, $p),
        );
    }

    // Constraints as Laravel writes them: "min_width=100", "ratio=3/2".
    public static function dimensions(string ...$constraints): Check {
        return new Check(
            'Dimensions',
            vec($constraints),
            ($v, $a, $x, $p) ==> $v->validateDimensions($a, $x, $p),
        );
    }

    public static function in(vec<arraykey> $values): Check {
        return new Check(
            'In',
            self::strings($values),
            ($v, $a, $x, $p) ==> $v->validateIn($a, $x, $p),
        );
    }

    public static function inArray(string $field): Check {
        return new Check(
            'InArray',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateInArray($a, $x, $p),
        );
    }

    public static function inArrayKeys(vec<string> $keys): Check {
        return new Check(
            'InArrayKeys',
            $keys,
            ($v, $a, $x, $p) ==> $v->validateInArrayKeys($a, $x, $p),
        );
    }

    public static function integer(bool $strict = false): Check {
        return new Check(
            'Integer',
            $strict ? vec['strict'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateInteger($a, $x, $p),
        );
    }

    public static function ip(): Check {
        return
            new Check('Ip', vec[], ($v, $a, $x, $_) ==> $v->validateIp($a, $x));
    }

    public static function ipv4(): Check {
        return new Check(
            'Ipv4',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateIpv4($a, $x),
        );
    }

    public static function ipv6(): Check {
        return new Check(
            'Ipv6',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateIpv6($a, $x),
        );
    }

    public static function json(): Check {
        return new Check(
            'Json',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateJson($a, $x),
        );
    }

    public static function list(): Check {
        return new Check(
            'List',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateList($a, $x),
        );
    }

    public static function lowercase(): Check {
        return new Check(
            'Lowercase',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateLowercase($a, $x),
        );
    }

    public static function lt(arraykey $fieldOrValue): Check {
        return new Check(
            'Lt',
            vec[(string)$fieldOrValue],
            ($v, $a, $x, $p) ==> $v->validateLt($a, $x, $p),
        );
    }

    public static function lte(arraykey $fieldOrValue): Check {
        return new Check(
            'Lte',
            vec[(string)$fieldOrValue],
            ($v, $a, $x, $p) ==> $v->validateLte($a, $x, $p),
        );
    }

    public static function macAddress(): Check {
        return new Check(
            'MacAddress',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateMacAddress($a, $x),
        );
    }

    public static function max(num $max): Check {
        return new Check(
            'Max',
            vec[(string)$max],
            ($v, $a, $x, $p) ==> $v->validateMax($a, $x, $p),
        );
    }

    public static function maxDigits(int $max): Check {
        return new Check(
            'MaxDigits',
            vec[(string)$max],
            ($v, $a, $x, $p) ==> $v->validateMaxDigits($a, $x, $p),
        );
    }

    public static function min(num $min): Check {
        return new Check(
            'Min',
            vec[(string)$min],
            ($v, $a, $x, $p) ==> $v->validateMin($a, $x, $p),
        );
    }

    public static function minDigits(int $min): Check {
        return new Check(
            'MinDigits',
            vec[(string)$min],
            ($v, $a, $x, $p) ==> $v->validateMinDigits($a, $x, $p),
        );
    }

    public static function missing(): Check {
        return new Check(
            'Missing',
            vec[],
            ($v, $a, $x, $p) ==> $v->validateMissing($a, $x, $p),
        );
    }

    public static function missingIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'MissingIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateMissingIf($a, $x, $p),
        );
    }

    public static function missingUnless(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'MissingUnless',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateMissingUnless($a, $x, $p),
        );
    }

    public static function missingWith(string ...$fields): Check {
        return new Check(
            'MissingWith',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateMissingWith($a, $x, $p),
        );
    }

    public static function missingWithAll(string ...$fields): Check {
        return new Check(
            'MissingWithAll',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateMissingWithAll($a, $x, $p),
        );
    }

    public static function multipleOf(num $value): Check {
        return new Check(
            'MultipleOf',
            vec[(string)$value],
            ($v, $a, $x, $p) ==> $v->validateMultipleOf($a, $x, $p),
        );
    }

    public static function notIn(vec<arraykey> $values): Check {
        return new Check(
            'NotIn',
            self::strings($values),
            ($v, $a, $x, $p) ==> $v->validateNotIn($a, $x, $p),
        );
    }

    public static function notRegex(string $pattern): Check {
        return new Check(
            'NotRegex',
            vec[$pattern],
            ($v, $a, $x, $p) ==> $v->validateNotRegex($a, $x, $p),
        );
    }

    public static function nullable(): Check {
        return new Check(
            'Nullable',
            vec[],
            ($v, $_, $_, $_) ==> $v->validateNullable(),
        );
    }

    public static function numeric(bool $strict = false): Check {
        return new Check(
            'Numeric',
            $strict ? vec['strict'] : vec[],
            ($v, $a, $x, $p) ==> $v->validateNumeric($a, $x, $p),
        );
    }

    public static function present(): Check {
        return new Check(
            'Present',
            vec[],
            ($v, $a, $x, $_) ==> $v->validatePresent($a, $x),
        );
    }

    public static function presentIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'PresentIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validatePresentIf($a, $x, $p),
        );
    }

    public static function presentUnless(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'PresentUnless',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validatePresentUnless($a, $x, $p),
        );
    }

    public static function presentWith(string ...$fields): Check {
        return new Check(
            'PresentWith',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validatePresentWith($a, $x, $p),
        );
    }

    public static function presentWithAll(string ...$fields): Check {
        return new Check(
            'PresentWithAll',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validatePresentWithAll($a, $x, $p),
        );
    }

    public static function prohibited(): Check {
        return new Check(
            'Prohibited',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateProhibited($a, $x),
        );
    }

    public static function prohibitedIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'ProhibitedIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateProhibitedIf($a, $x, $p),
        );
    }

    public static function prohibitedIfAccepted(string $field): Check {
        return new Check(
            'ProhibitedIfAccepted',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateProhibitedIfAccepted($a, $x, $p),
        );
    }

    public static function prohibitedIfDeclined(string $field): Check {
        return new Check(
            'ProhibitedIfDeclined',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateProhibitedIfDeclined($a, $x, $p),
        );
    }

    public static function prohibitedUnless(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'ProhibitedUnless',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateProhibitedUnless($a, $x, $p),
        );
    }

    public static function prohibits(string ...$fields): Check {
        return new Check(
            'Prohibits',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateProhibits($a, $x, $p),
        );
    }

    public static function regex(string $pattern): Check {
        return new Check(
            'Regex',
            vec[$pattern],
            ($v, $a, $x, $p) ==> $v->validateRegex($a, $x, $p),
        );
    }

    public static function required(): Check {
        return new Check(
            'Required',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateRequired($a, $x),
        );
    }

    public static function requiredArrayKeys(vec<string> $keys): Check {
        return new Check(
            'RequiredArrayKeys',
            $keys,
            ($v, $a, $x, $p) ==> $v->validateRequiredArrayKeys($a, $x, $p),
        );
    }

    public static function requiredIf(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'RequiredIf',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateRequiredIf($a, $x, $p),
        );
    }

    public static function requiredIfAccepted(string $field): Check {
        return new Check(
            'RequiredIfAccepted',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateRequiredIfAccepted($a, $x, $p),
        );
    }

    public static function requiredIfDeclined(string $field): Check {
        return new Check(
            'RequiredIfDeclined',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateRequiredIfDeclined($a, $x, $p),
        );
    }

    public static function requiredUnless(
        string $other,
        vec<DependentValue> $values,
    ): Check {
        return new Check(
            'RequiredUnless',
            self::dependent($other, $values),
            ($v, $a, $x, $p) ==> $v->validateRequiredUnless($a, $x, $p),
        );
    }

    public static function requiredWith(string ...$fields): Check {
        return new Check(
            'RequiredWith',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateRequiredWith($a, $x, $p),
        );
    }

    public static function requiredWithAll(string ...$fields): Check {
        return new Check(
            'RequiredWithAll',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateRequiredWithAll($a, $x, $p),
        );
    }

    public static function requiredWithout(string ...$fields): Check {
        return new Check(
            'RequiredWithout',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateRequiredWithout($a, $x, $p),
        );
    }

    public static function requiredWithoutAll(string ...$fields): Check {
        return new Check(
            'RequiredWithoutAll',
            vec($fields),
            ($v, $a, $x, $p) ==> $v->validateRequiredWithoutAll($a, $x, $p),
        );
    }

    public static function same(string $field): Check {
        return new Check(
            'Same',
            vec[$field],
            ($v, $a, $x, $p) ==> $v->validateSame($a, $x, $p),
        );
    }

    public static function size(num $size): Check {
        return new Check(
            'Size',
            vec[(string)$size],
            ($v, $a, $x, $p) ==> $v->validateSize($a, $x, $p),
        );
    }

    public static function sometimes(): Check {
        return new Check(
            'Sometimes',
            vec[],
            ($v, $_, $_, $_) ==> $v->validateSometimes(),
        );
    }

    public static function startsWith(string ...$prefixes): Check {
        return new Check(
            'StartsWith',
            vec($prefixes),
            ($v, $a, $x, $p) ==> $v->validateStartsWith($a, $x, $p),
        );
    }

    public static function string(): Check {
        return new Check(
            'String',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateString($a, $x),
        );
    }

    public static function timezone(
        string $group = 'all',
        ?string $country = null,
    ): Check {
        return new Check(
            'Timezone',
            $country is null ? vec[$group] : vec[$group, $country],
            ($v, $a, $x, $p) ==> $v->validateTimezone($a, $x, $p),
        );
    }

    public static function ulid(): Check {
        return new Check(
            'Ulid',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateUlid($a, $x),
        );
    }

    public static function uppercase(): Check {
        return new Check(
            'Uppercase',
            vec[],
            ($v, $a, $x, $_) ==> $v->validateUppercase($a, $x),
        );
    }

    public static function url(string ...$protocols): Check {
        return new Check(
            'Url',
            vec($protocols),
            ($v, $a, $x, $p) ==> $v->validateUrl($a, $x, $p),
        );
    }

    public static function uuid(?arraykey $version = null): Check {
        return new Check(
            'Uuid',
            $version is null ? vec[] : vec[(string)$version],
            ($v, $a, $x, $p) ==> $v->validateUuid($a, $x, $p),
        );
    }

    // "other,value..." with booleans and null written the way Laravel's
    // string rules write them.
    private static function dependent(
        string $other,
        vec<DependentValue> $values,
    ): vec<string> {
        return Vec\concat(
            vec[$other],
            Vec\map($values, $value ==> {
                if ($value is null) return 'null';
                if ($value is bool) return $value ? 'true' : 'false';
                return (string)$value;
            }),
        );
    }

    private static function strings(vec<arraykey> $values): vec<string> {
        return Vec\map($values, $value ==> (string)$value);
    }
}
