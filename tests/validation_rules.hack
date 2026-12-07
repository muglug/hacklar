namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};
use type HH\Lib\Ref;
use type HackCompat\Validation\{Check, Rules};
use type Illuminate\Validation\{ValidationException, Validator};

<<__EntryPoint>>
function validation_rules_tests(): void {
    presence_rules();
    dependent_rules();
    text_rules();
    number_and_size_rules();
    date_rules();
    format_rules();
    list_rules();
    laravel_distinct_rules();
    exclude_rules();
    rule_messages();
    validator_controls();
    validator_extensions();
    echo "Validation rules passed\n";
}

function check_rule(
    string $label,
    Check $rule,
    dict<arraykey, mixed> $data,
    bool $expected,
    vec<Check> $with = vec[],
    string $field = 'x',
): void {
    $validator = new Validator(null, $data);
    $validator->setRules(dict[$field => Vec\concat($with, vec[$rule])]);
    $passes = $validator->passes();
    invariant(
        $passes === $expected,
        '%s should %s: %s',
        $label,
        $expected ? 'pass' : 'fail',
        Str\join(Vec\flatten(vec($validator->errors()->messages())), ' | '),
    );
}

function presence_rules(): void {
    check_rule('required', Rules::required(), dict['x' => 'a'], true);
    check_rule('required missing', Rules::required(), dict[], false);
    check_rule('required blank', Rules::required(), dict['x' => ' '], false);
    check_rule(
        'required empty list',
        Rules::required(),
        dict['x' => vec[]],
        false,
    );
    check_rule('filled missing', Rules::filled(), dict[], true);
    check_rule('filled blank', Rules::filled(), dict['x' => ''], false);
    check_rule('present null', Rules::present(), dict['x' => null], true);
    check_rule('present missing', Rules::present(), dict[], false);
    check_rule('missing', Rules::missing(), dict[], true);
    check_rule('missing present', Rules::missing(), dict['x' => 'a'], false);
    check_rule('prohibited missing', Rules::prohibited(), dict[], true);
    check_rule('prohibited blank', Rules::prohibited(), dict['x' => ''], true);
    check_rule('prohibited', Rules::prohibited(), dict['x' => 'a'], false);
    check_rule('accepted', Rules::accepted(), dict['x' => 'yes'], true);
    check_rule('accepted true', Rules::accepted(), dict['x' => true], true);
    check_rule('accepted no', Rules::accepted(), dict['x' => 'no'], false);
    check_rule('accepted missing', Rules::accepted(), dict[], false);
    check_rule('declined', Rules::declined(), dict['x' => 'off'], true);
    check_rule('declined yes', Rules::declined(), dict['x' => 'yes'], false);
    check_rule(
        'sometimes missing',
        Rules::required(),
        dict[],
        true,
        vec[Rules::sometimes()],
    );
    check_rule(
        'sometimes blank',
        Rules::required(),
        dict['x' => ''],
        false,
        vec[Rules::sometimes()],
    );
    check_rule(
        'nullable',
        Rules::string(),
        dict['x' => null],
        true,
        vec[Rules::nullable()],
    );
    check_rule(
        'null without nullable',
        Rules::string(),
        dict['x' => null],
        false,
    );
}

function dependent_rules(): void {
    check_rule(
        'accepted_if',
        Rules::acceptedIf('t', vec['on']),
        dict['t' => 'on'],
        false,
    );
    check_rule(
        'accepted_if other',
        Rules::acceptedIf('t', vec['on']),
        dict['t' => 'off'],
        true,
    );
    check_rule(
        'declined_if',
        Rules::declinedIf('t', vec[1]),
        dict['t' => '1', 'x' => 'no'],
        true,
    );
    check_rule(
        'declined_if yes',
        Rules::declinedIf('t', vec[1]),
        dict['t' => '1', 'x' => 'yes'],
        false,
    );
    check_rule(
        'required_if',
        Rules::requiredIf('t', vec['1']),
        dict['t' => '1'],
        false,
    );
    check_rule(
        'required_if bool',
        Rules::requiredIf('t', vec[true]),
        dict['t' => true],
        false,
    );
    check_rule(
        'required_if other',
        Rules::requiredIf('t', vec['1']),
        dict['t' => '2'],
        true,
    );
    check_rule(
        'required_if null',
        Rules::requiredIf('t', vec[null]),
        dict['t' => null],
        false,
    );
    check_rule(
        'required_unless',
        Rules::requiredUnless('t', vec['1']),
        dict['t' => '2'],
        false,
    );
    check_rule(
        'required_if_accepted',
        Rules::requiredIfAccepted('t'),
        dict['t' => 'yes'],
        false,
    );
    check_rule(
        'required_if_declined',
        Rules::requiredIfDeclined('t'),
        dict['t' => 'no'],
        false,
    );
    check_rule(
        'required_with',
        Rules::requiredWith('t'),
        dict['t' => 'a'],
        false,
    );
    check_rule('required_with none', Rules::requiredWith('t'), dict[], true);
    check_rule(
        'required_with_all',
        Rules::requiredWithAll('t', 'u'),
        dict['t' => 'a'],
        true,
    );
    check_rule(
        'required_with_all both',
        Rules::requiredWithAll('t', 'u'),
        dict['t' => 'a', 'u' => 'b'],
        false,
    );
    check_rule('required_without', Rules::requiredWithout('t'), dict[], false);
    check_rule(
        'required_without_all',
        Rules::requiredWithoutAll('t', 'u'),
        dict['u' => 'b'],
        true,
    );
    check_rule(
        'required_without_all none',
        Rules::requiredWithoutAll('t', 'u'),
        dict[],
        false,
    );
    check_rule(
        'present_if',
        Rules::presentIf('t', vec['1']),
        dict['t' => '1'],
        false,
    );
    check_rule(
        'present_unless',
        Rules::presentUnless('t', vec['1']),
        dict['t' => '1'],
        true,
    );
    check_rule('present_with', Rules::presentWith('t'), dict['t' => 1], false);
    check_rule(
        'present_with_all',
        Rules::presentWithAll('t', 'u'),
        dict['t' => 1, 'u' => 2, 'x' => null],
        true,
    );
    check_rule(
        'missing_if',
        Rules::missingIf('t', vec['1']),
        dict['t' => '1', 'x' => 'a'],
        false,
    );
    check_rule(
        'missing_unless',
        Rules::missingUnless('t', vec['1']),
        dict['t' => '1', 'x' => 'a'],
        true,
    );
    check_rule(
        'missing_with',
        Rules::missingWith('t'),
        dict['t' => 1, 'x' => 'a'],
        false,
    );
    check_rule(
        'missing_with_all',
        Rules::missingWithAll('t', 'u'),
        dict['t' => 1, 'x' => 'a'],
        true,
    );
    check_rule(
        'prohibited_if',
        Rules::prohibitedIf('t', vec['1']),
        dict['t' => '1', 'x' => 'a'],
        false,
    );
    check_rule(
        'prohibited_if_accepted',
        Rules::prohibitedIfAccepted('t'),
        dict['t' => 'yes', 'x' => 'a'],
        false,
    );
    check_rule(
        'prohibited_if_declined',
        Rules::prohibitedIfDeclined('t'),
        dict['t' => 'yes', 'x' => 'a'],
        true,
    );
    check_rule(
        'prohibited_unless',
        Rules::prohibitedUnless('t', vec['1']),
        dict['t' => '2', 'x' => 'a'],
        false,
    );
    check_rule(
        'prohibits',
        Rules::prohibits('y'),
        dict['x' => 'a', 'y' => 'b'],
        false,
    );
    check_rule(
        'prohibits missing',
        Rules::prohibits('y'),
        dict['x' => 'a'],
        true,
    );
    check_rule('same', Rules::same('y'), dict['x' => 'a', 'y' => 'a'], true);
    check_rule(
        'same differs',
        Rules::same('y'),
        dict['x' => 'a', 'y' => 'b'],
        false,
    );
    check_rule(
        'different',
        Rules::different('y'),
        dict['x' => 'a', 'y' => 'a'],
        false,
    );
    check_rule(
        'confirmed',
        Rules::confirmed(),
        dict['x' => 'a', 'x_confirmation' => 'a'],
        true,
    );
    check_rule(
        'confirmed other',
        Rules::confirmed('repeat'),
        dict['x' => 'a', 'repeat' => 'b'],
        false,
    );
    // Wildcard parameters follow the attribute's own position.
    check_rule(
        'wildcard same',
        Rules::same('rows.*.b'),
        dict['rows' => vec[dict['a' => 1, 'b' => 1], dict['a' => 2, 'b' => 3]]],
        false,
        vec[],
        'rows.*.a',
    );
}

function text_rules(): void {
    check_rule('string', Rules::string(), dict['x' => 'a'], true);
    check_rule('string int', Rules::string(), dict['x' => 1], false);
    check_rule('alpha', Rules::alpha(), dict['x' => 'abé'], true);
    check_rule('alpha ascii', Rules::alpha(true), dict['x' => 'abé'], false);
    check_rule('alpha digits', Rules::alpha(), dict['x' => 'ab1'], false);
    check_rule('alpha_dash', Rules::alphaDash(), dict['x' => 'a-b_1'], true);
    check_rule(
        'alpha_dash space',
        Rules::alphaDash(true),
        dict['x' => 'a b'],
        false,
    );
    check_rule('alpha_num', Rules::alphaNum(), dict['x' => 'ab12'], true);
    check_rule(
        'alpha_num dash',
        Rules::alphaNum(true),
        dict['x' => 'a-1'],
        false,
    );
    check_rule('ascii', Rules::ascii(), dict['x' => 'abc'], true);
    check_rule('ascii accent', Rules::ascii(), dict['x' => 'é'], false);
    check_rule('lowercase', Rules::lowercase(), dict['x' => 'abc'], true);
    check_rule(
        'lowercase upper',
        Rules::lowercase(),
        dict['x' => 'Abc'],
        false,
    );
    check_rule('uppercase', Rules::uppercase(), dict['x' => 'ABC'], true);
    check_rule(
        'starts_with',
        Rules::startsWith('b', 'a'),
        dict['x' => 'abc'],
        true,
    );
    check_rule(
        'doesnt_start_with',
        Rules::doesntStartWith('a'),
        dict['x' => 'abc'],
        false,
    );
    check_rule('ends_with', Rules::endsWith('c'), dict['x' => 'abc'], true);
    check_rule(
        'doesnt_end_with',
        Rules::doesntEndWith('z'),
        dict['x' => 'abc'],
        true,
    );
    check_rule('in', Rules::in(vec['a', 'b']), dict['x' => 'a'], true);
    check_rule('in other', Rules::in(vec['a', 'b']), dict['x' => 'c'], false);
    check_rule('in number', Rules::in(vec[1, 2]), dict['x' => 2], true);
    check_rule(
        'in array',
        Rules::in(vec['a', 'b']),
        dict['x' => vec['a', 'b']],
        true,
        vec[Rules::array()],
    );
    check_rule('not_in', Rules::notIn(vec['a']), dict['x' => 'b'], true);
    check_rule(
        'not_in numeric',
        Rules::notIn(vec['1']),
        dict['x' => '1.0'],
        false,
    );
    check_rule('regex', Rules::regex('/^a/'), dict['x' => 'abc'], true);
    check_rule(
        'regex no match',
        Rules::regex('/^a/'),
        dict['x' => 'bc'],
        false,
    );
    check_rule('not_regex', Rules::notRegex('/\\d/'), dict['x' => 'a1'], false);
    check_rule('encoding', Rules::encoding('UTF-8'), dict['x' => 'abc'], true);
    check_rule(
        'encoding invalid',
        Rules::encoding('UTF-8'),
        dict['x' => "\xff"],
        false,
    );
}

function number_and_size_rules(): void {
    check_rule('numeric', Rules::numeric(), dict['x' => '1.5'], true);
    check_rule('numeric text', Rules::numeric(), dict['x' => 'abc'], false);
    check_rule('numeric strict', Rules::numeric(true), dict['x' => '1'], false);
    check_rule(
        'numeric strict int',
        Rules::numeric(true),
        dict['x' => 1],
        true,
    );
    check_rule('integer', Rules::integer(), dict['x' => '12'], true);
    check_rule('integer float', Rules::integer(), dict['x' => '1.5'], false);
    check_rule(
        'integer strict',
        Rules::integer(true),
        dict['x' => '12'],
        false,
    );
    check_rule('boolean', Rules::boolean(), dict['x' => '0'], true);
    check_rule('boolean word', Rules::boolean(), dict['x' => 'yes'], false);
    check_rule('boolean strict', Rules::boolean(true), dict['x' => 1], false);
    check_rule('decimal', Rules::decimal(2), dict['x' => '1.25'], true);
    check_rule('decimal places', Rules::decimal(2), dict['x' => '1.2'], false);
    check_rule('decimal range', Rules::decimal(1, 3), dict['x' => '1.2'], true);
    check_rule('digits', Rules::digits(3), dict['x' => '123'], true);
    check_rule('digits letters', Rules::digits(3), dict['x' => '12a'], false);
    check_rule('digits length', Rules::digits(3), dict['x' => 1234], false);
    check_rule(
        'digits_between',
        Rules::digitsBetween(2, 4),
        dict['x' => '1'],
        false,
    );
    check_rule('max_digits', Rules::maxDigits(3), dict['x' => '1234'], false);
    check_rule('min_digits', Rules::minDigits(2), dict['x' => '12'], true);
    check_rule('multiple_of', Rules::multipleOf(5), dict['x' => 10], true);
    check_rule('multiple_of no', Rules::multipleOf(5), dict['x' => 7], false);
    check_rule(
        'multiple_of decimal',
        Rules::multipleOf(0.5),
        dict['x' => '1.5'],
        true,
    );
    check_rule('max string', Rules::max(3), dict['x' => 'abcd'], false);
    check_rule('max list', Rules::max(3), dict['x' => vec[1, 2, 3]], true);
    check_rule(
        'max numeric',
        Rules::max(10),
        dict['x' => '11'],
        false,
        vec[Rules::numeric()],
    );
    check_rule(
        'max numeric string length',
        Rules::max(10),
        dict['x' => '11'],
        true,
    );
    check_rule('min', Rules::min(2), dict['x' => 'a'], false);
    check_rule('between', Rules::between(2, 4), dict['x' => 'abc'], true);
    check_rule(
        'between long',
        Rules::between(2, 4),
        dict['x' => 'abcde'],
        false,
    );
    check_rule(
        'between numeric',
        Rules::between(1, 10),
        dict['x' => '5'],
        true,
        vec[Rules::integer()],
    );
    check_rule('size', Rules::size(3), dict['x' => vec[1, 2, 3]], true);
    check_rule('size string', Rules::size(3), dict['x' => 'ab'], false);
    check_rule('gt field', Rules::gt('y'), dict['x' => 5, 'y' => 3], true);
    check_rule('gt value', Rules::gt(10), dict['x' => 5], false);
    check_rule('gte', Rules::gte(5), dict['x' => 5], true);
    check_rule(
        'lt strings',
        Rules::lt('y'),
        dict['x' => 'ab', 'y' => 'abc'],
        true,
    );
    check_rule(
        'lt mixed types',
        Rules::lt('y'),
        dict['x' => 'ab', 'y' => 3],
        false,
    );
    check_rule('lte', Rules::lte(3), dict['x' => 3], true);
    check_rule('lte text', Rules::lte(3), dict['x' => 'abc'], false);
}

function date_rules(): void {
    check_rule('date', Rules::date(), dict['x' => '2020-02-29'], true);
    check_rule(
        'date invalid day',
        Rules::date(),
        dict['x' => '2020-02-30'],
        false,
    );
    check_rule('date text', Rules::date(), dict['x' => 'not a date'], false);
    check_rule(
        'date_format',
        Rules::dateFormat('Y-m-d'),
        dict['x' => '2020-01-01'],
        true,
    );
    check_rule(
        'date_format other',
        Rules::dateFormat('Y-m-d'),
        dict['x' => '01/01/2020'],
        false,
    );
    check_rule(
        'before',
        Rules::before('2020-01-01'),
        dict['x' => '2019-12-31'],
        true,
    );
    check_rule(
        'before later',
        Rules::before('2020-01-01'),
        dict['x' => '2020-01-02'],
        false,
    );
    check_rule(
        'before_or_equal',
        Rules::beforeOrEqual('2020-01-01'),
        dict['x' => '2020-01-01'],
        true,
    );
    check_rule(
        'after',
        Rules::after('2020-01-01'),
        dict['x' => '2020-06-01'],
        true,
    );
    check_rule(
        'after_or_equal field',
        Rules::afterOrEqual('start'),
        dict['start' => '2020-01-01', 'x' => '2020-01-01'],
        true,
    );
    check_rule(
        'after field',
        Rules::after('start'),
        dict['start' => '2020-01-02', 'x' => '2020-01-01'],
        false,
    );
    check_rule(
        'date_equals',
        Rules::dateEquals('2020-01-01'),
        dict['x' => '2020-01-01'],
        true,
    );
    check_rule(
        'before with format',
        Rules::before('02/01/2020'),
        dict['x' => '01/01/2020'],
        true,
        vec[Rules::dateFormat('d/m/Y')],
    );
    check_rule(
        'timezone',
        Rules::timezone(),
        dict['x' => 'Europe/London'],
        true,
    );
    check_rule(
        'timezone unknown',
        Rules::timezone(),
        dict['x' => 'Mars/Base'],
        false,
    );
    check_rule(
        'timezone group',
        Rules::timezone('europe'),
        dict['x' => 'America/New_York'],
        false,
    );
    check_rule(
        'timezone country',
        Rules::timezone('per_country', 'us'),
        dict['x' => 'America/New_York'],
        true,
    );
}

function format_rules(): void {
    check_rule('email', Rules::email(), dict['x' => 'a@example.com'], true);
    check_rule(
        'email invalid',
        Rules::email('filter'),
        dict['x' => 'nope'],
        false,
    );
    check_rule('url', Rules::url(), dict['x' => 'https://laravel.com'], true);
    check_rule('url invalid', Rules::url(), dict['x' => 'nope'], false);
    check_rule(
        'url protocol',
        Rules::url('https'),
        dict['x' => 'http://a.com'],
        false,
    );
    check_rule(
        'uuid',
        Rules::uuid(),
        dict['x' => 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11'],
        true,
    );
    check_rule(
        'uuid version',
        Rules::uuid(4),
        dict['x' => 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11'],
        true,
    );
    check_rule(
        'uuid other version',
        Rules::uuid(1),
        dict['x' => 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11'],
        false,
    );
    check_rule(
        'ulid',
        Rules::ulid(),
        dict['x' => '01ARZ3NDEKTSV4RRFFQ69G5FAV'],
        true,
    );
    check_rule('ulid invalid', Rules::ulid(), dict['x' => 'abc'], false);
    check_rule('ip', Rules::ip(), dict['x' => '127.0.0.1'], true);
    check_rule('ipv4', Rules::ipv4(), dict['x' => '::1'], false);
    check_rule('ipv6', Rules::ipv6(), dict['x' => '::1'], true);
    check_rule(
        'mac_address',
        Rules::macAddress(),
        dict['x' => '00:1A:2B:3C:4D:5E'],
        true,
    );
    check_rule(
        'mac_address invalid',
        Rules::macAddress(),
        dict['x' => 'zz'],
        false,
    );
    check_rule('json', Rules::json(), dict['x' => '{"a":1}'], true);
    check_rule('json invalid', Rules::json(), dict['x' => '{bad'], false);
    check_rule('hex_color', Rules::hexColor(), dict['x' => '#fff'], true);
    check_rule('hex_color bare', Rules::hexColor(), dict['x' => 'fff'], false);
    check_rule('base64', Rules::base64(), dict['x' => 'aGVsbG8='], true);
    check_rule(
        'base64 invalid',
        Rules::base64(),
        dict['x' => 'not base64!'],
        false,
    );
    check_rule('active_url number', Rules::activeUrl(), dict['x' => 5], false);
}

function list_rules(): void {
    check_rule('array', Rules::array(), dict['x' => dict['a' => 1]], true);
    check_rule('array text', Rules::array(), dict['x' => 'a'], false);
    check_rule(
        'array keys',
        Rules::array(vec['a']),
        dict['x' => dict['a' => 1, 'b' => 2]],
        false,
    );
    check_rule(
        'array_keys',
        Rules::arrayKeys(vec['a', 'b']),
        dict['x' => dict['a' => 1]],
        true,
    );
    check_rule(
        'required_array_keys',
        Rules::requiredArrayKeys(vec['a']),
        dict['x' => dict['b' => 1]],
        false,
    );
    check_rule(
        'in_array_keys',
        Rules::inArrayKeys(vec['a']),
        dict['x' => dict['a' => 1]],
        true,
    );
    check_rule('list', Rules::list(), dict['x' => vec[1, 2]], true);
    check_rule('list map', Rules::list(), dict['x' => dict['a' => 1]], false);
    check_rule(
        'contains',
        Rules::contains(vec['a']),
        dict['x' => vec['a', 'b']],
        true,
    );
    check_rule(
        'contains missing',
        Rules::contains(vec['a']),
        dict['x' => vec['b']],
        false,
    );
    check_rule(
        'doesnt_contain',
        Rules::doesntContain(vec['x']),
        dict['x' => vec['x']],
        false,
    );
    check_rule(
        'in_array',
        Rules::inArray('options.*'),
        dict['options' => vec['a', 'b'], 'x' => 'a'],
        true,
    );
    check_rule(
        'in_array missing',
        Rules::inArray('options.*'),
        dict['options' => vec['a', 'b'], 'x' => 'c'],
        false,
    );
    check_rule(
        'distinct',
        Rules::distinct(),
        dict['items' => vec['a', 'b']],
        true,
        vec[],
        'items.*',
    );
    check_rule(
        'distinct repeated',
        Rules::distinct(),
        dict['items' => vec['a', 'a']],
        false,
        vec[],
        'items.*',
    );
    check_rule(
        'distinct loose',
        Rules::distinct(),
        dict['items' => vec['1', 1]],
        false,
        vec[],
        'items.*',
    );
    check_rule(
        'distinct strict',
        Rules::distinct(true),
        dict['items' => vec['1', 1]],
        true,
        vec[],
        'items.*',
    );
    check_rule(
        'distinct ignore case',
        Rules::distinct(false, true),
        dict['items' => vec['A', 'a']],
        false,
        vec[],
        'items.*',
    );
}

// Cases from Laravel's testValidateDistinct: the keys that fail. The
// trailing newline case fails only foo.0, as Laravel's /^abc$/iu matches
// "ABC\n" but /^ABC\n$/iu doesn't match "abc".
function laravel_distinct_rules(): void {
    $case = (
        string $label,
        mixed $items,
        bool $strict,
        bool $ignoreCase,
        vec<string> $failing,
    ) ==> {
        $validator = new Validator(null, dict['foo' => $items]);
        $validator->setRules(
            dict['foo.*' => vec[Rules::distinct($strict, $ignoreCase)]],
        );
        $validator->passes();
        $keys = Vec\keys($validator->errors()->messages());
        invariant(
            $keys === $failing,
            '%s failed %s, expected %s',
            $label,
            Str\join($keys, ','),
            Str\join($failing, ','),
        );
    };
    $case('accents', vec['à', 'À'], false, true, vec['foo.0', 'foo.1']);
    $case('slash', vec['f/oo', 'F/OO'], false, true, vec['foo.0', 'foo.1']);
    $case('numbers ignore case', vec['1', '11'], false, true, vec[]);
    $case(
        'zero padding',
        vec['0100', '100'],
        false,
        false,
        vec['foo.0', 'foo.1'],
    );
    $case('zero padding strict', vec['0100', '100'], true, false, vec[]);
    $case(
        'loose numbers',
        vec['bar', 1, '1.0'],
        false,
        false,
        vec['foo.1', 'foo.2'],
    );
    $case(
        'true equals strings',
        vec['bar', 'baz', true],
        false,
        false,
        vec['foo.0', 'foo.1', 'foo.2'],
    );
    $case(
        'kelvin sign',
        vec['bar', "\u{212A}", 'k'],
        false,
        true,
        vec['foo.1', 'foo.2'],
    );
    $case('invalid utf-8', vec["caf\xE9", 'bar'], false, true, vec[]);
    $case(
        'invalid utf-8 repeated',
        vec["caf\xE9", "caf\xE9"],
        false,
        true,
        vec['foo.0', 'foo.1'],
    );
    $case(
        'invalid among valid',
        vec["\xFF", 'bar', 'BAR'],
        false,
        true,
        vec['foo.1', 'foo.2'],
    );
    $case(
        'large numbers',
        vec['99999999999999999999', '099999999999999999999', '1e400', '2e400'],
        false,
        false,
        vec[],
    );
    $case(
        'large numbers equal as floats',
        vec['99999999999999999999', 1e20, '1e400', \INF],
        false,
        false,
        vec['foo.0', 'foo.1', 'foo.2', 'foo.3'],
    );
    $case('trailing newline', vec['abc', "ABC\n"], false, true, vec['foo.0']);
}

function exclude_rules(): void {
    $validator = new Validator(null, dict['t' => '1', 'x' => 'a', 'y' => 'b']);
    $validator->setRules(dict[
        't' => vec[Rules::string()],
        'x' => vec[Rules::excludeIf('t', vec['1']), Rules::integer()],
        'y' => vec[Rules::exclude()],
    ]);
    invariant(
        $validator->validate() === dict['t' => '1'],
        'excluded attributes are skipped and left out',
    );

    $validator = new Validator(null, dict['t' => '2', 'x' => 'a']);
    $validator->setRules(dict[
        'x' => vec[Rules::excludeUnless('t', vec['1']), Rules::string()],
        'z' => vec[Rules::excludeWith('t'), Rules::required()],
        'w' => vec[Rules::excludeWithout('missing'), Rules::required()],
    ]);
    invariant(
        $validator->passes() && $validator->validated() === dict[],
        'exclude_unless, exclude_with and exclude_without',
    );
}

function rule_messages(): void {
    $validator = new Validator(null, dict[
        'first_name' => '',
        'age' => '20',
        'nick' => 'abcd',
        'role' => 'admin',
        'items' => vec[dict['name' => 'a'], dict[]],
    ]);
    $validator->setRules(dict[
        'first_name' => vec[Rules::required(), Rules::string()],
        'age' => vec[Rules::numeric(), Rules::max(10)],
        'nick' => vec[Rules::max(3)],
        'title' => vec[Rules::requiredIf('role', vec['admin'])],
        'items.*.name' => vec[Rules::required()],
        'code' => vec[Rules::required()->withMessage('Send the :attribute.')],
    ]);
    $errors = $validator->errors()->messages();
    invariant(
        idx($errors, 'first_name') === vec['The first name field is required.'],
        'an implicit failure stops the attribute: %s',
        Str\join(idx($errors, 'first_name') ?? vec[], ' | '),
    );
    invariant(
        idx($errors, 'age') ===
            vec['The age field must not be greater than 10.'],
        'numeric size message',
    );
    invariant(
        idx($errors, 'nick') ===
            vec['The nick field must not be greater than 3 characters.'],
        'string size message',
    );
    invariant(
        idx($errors, 'title') ===
            vec['The title field is required when role is admin.'],
        'dependent message',
    );
    invariant(
        idx($errors, 'items.1.name') ===
            vec['The items.1.name field is required.'],
        'wildcard attributes keep their concrete name',
    );
    invariant(
        idx($errors, 'code') === vec['Send the code.'],
        'a check can carry its own message',
    );
    invariant(
        idx($validator->failed(), 'first_name') === dict['Required' => vec[]] &&
            idx($validator->failed(), 'title') ===
                dict['RequiredIf' => vec['role', 'admin']],
        'failed rules are recorded',
    );

    $validator = new Validator(null, dict['items' => vec[dict[]]]);
    $validator->setRules(dict['items.*.name' => vec[Rules::required()]]);
    $messages = $validator->setCustomMessages(dict[
        'items.*.name.required' =>
            'Item :position (:ordinal-position) needs a :Attribute',
    ])
        ->setImplicitAttributesFormatter($_attribute ==> 'name')
        ->messages()
        ->messages();
    invariant(
        idx($messages, 'items.0.name') === vec['Item 1 (1st) needs a Name'],
        'custom wildcard message with placeholders: %s',
        Str\join(
            idx($validator->messages()->messages(), 'items.0.name') ?? vec[],
            ' | ',
        ),
    );

    $validator = new Validator(
        null,
        dict['email' => '', 'state' => 'x', 'n' => 5, 'm' => 3],
    );
    $validator->setRules(dict[
        'email' => vec[Rules::required()],
        'state' => vec[Rules::in(vec['ca', 'ny'])],
        'n' => vec[Rules::lt('m')],
    ]);
    $bag = $validator->setAttributeNames(dict['email' => 'e-mail address'])
        ->addCustomAttributes(dict['state' => 'home state'])
        ->setValueNames(dict['state' => dict['ca' => 'California']])
        ->addCustomValues(dict['n' => dict['5' => 'five']])
        ->getMessageBag()
        ->messages();
    invariant(
        idx($bag, 'email') === vec['The e-mail address field is required.'] &&
            idx($bag, 'state') === vec['The selected home state is invalid.'] &&
            idx($bag, 'n') === vec['The n field must be less than 3.'],
        'custom attribute names and size placeholders: %s',
        Str\join(Vec\flatten(vec($bag)), ' | '),
    );

    $validator = new Validator(null, dict['x' => 5]);
    $validator->setRules(
        dict['x' => vec[Rules::bail(), Rules::string(), Rules::min(3)]],
    );
    invariant(
        C\count(idx($validator->errors()->messages(), 'x') ?? vec[]) === 1,
        'bail stops at the first failure',
    );
    $validator = new Validator(null, dict['x' => 5]);
    $validator->setRules(dict['x' => vec[Rules::string(), Rules::min(3)]]);
    invariant(
        C\count(idx($validator->errors()->messages(), 'x') ?? vec[]) === 2,
        'without bail every rule runs',
    );

    $validator = new Validator(null, dict[]);
    $validator->setRules(dict['x' => vec[Validator::extension('shiny')]]);
    $validator->addImplicitExtension(
        'shiny',
        ($_a, $_v, $_p, $_validator) ==> false,
    );
    $validator->setFallbackMessages(
        dict['shiny' => 'The :attribute must shine.'],
    );
    invariant(
        idx($validator->errors()->messages(), 'x') === vec['The x must shine.'],
        'fallback messages for extensions',
    );
}

function validator_controls(): void {
    $validator = new Validator(
        null,
        dict['name' => 'Ada', 'age' => 'old', 'tags' => vec['a']],
    );
    $validator->setRules(dict['name' => vec[Rules::string()]]);
    $validator->appendRules(dict['age' => vec[Rules::integer()]])
        ->addRules(dict['tags.*' => vec[Rules::string()]]);
    invariant(
        $validator->hasRule('age', 'Integer') &&
            !$validator->hasRule('age', vec['String']) &&
            $validator->hasRule('tags.0', 'String') &&
            C\count($validator->getRules()) === 3 &&
            C\count($validator->getRulesWithoutPlaceholders()) === 3,
        'rules are registered by concrete attribute',
    );
    invariant(
        $validator->valid() === dict['name' => 'Ada', 'tags' => vec['a']] &&
            $validator->invalid() === dict['age' => 'old'],
        'valid and invalid input',
    );
    $failed = new Ref(false);
    $same = $validator->whenFails(
        $_ ==> {
            $failed->value = true;
        },
        $_ ==> {},
    );
    invariant(
        $failed->value && $same === $validator,
        'whenFails runs on failure',
    );
    try {
        $validated = $validator->validateWithBag('profile');
        invariant_violation(
            'validateWithBag threw nothing for %d keys',
            C\count($validated),
        );
    } catch (ValidationException $e) {
        invariant($e->errorBag === 'profile', 'the error bag is set');
    }
    $custom = $validator->setException(
        $failed ==> new ValidationException($failed, null, 'custom'),
    );
    try {
        $custom->check();
        invariant_violation('check threw nothing');
    } catch (ValidationException $e) {
        invariant(
            $e->errorBag === 'custom' && $custom->getException() is nonnull,
            'a custom exception factory builds the failure',
        );
    }
    $validator->setException(null);

    $validator->setValue('age', '42');
    invariant(
        $validator->getValue('age') === '42' && $validator->passes(),
        'setValue updates the checked input',
    );
    $data = $validator
        ->setData(dict['name' => 'Ada', 'age' => 'x', 'tags' => vec[1, 2]])
        ->attributes();
    invariant(
        idx($data, 'age') === 'x' &&
            C\count($validator->errors()->messages()) === 3,
        'setData reruns the rules: %s',
        Str\join(Vec\keys($validator->errors()->messages()), ', '),
    );
    $passed = new Ref(false);
    $passing = (new Validator(null, dict['x' => 'a']))
        ->setRules(dict['x' => vec[Rules::string()]])
        ->whenPasses(
            $_ ==> {
                $passed->value = true;
            },
            $_ ==> {},
        );
    invariant(
        $passed->value && $passing->passes(),
        'whenPasses runs on success',
    );

    $stopping = new Validator(null, dict[]);
    $stopping->stopOnFirstFailure();
    $stopping->setRules(dict[
        'a' => vec[Rules::required()],
        'b' => vec[Rules::required()],
    ]);
    invariant(
        Vec\keys($stopping->errors()->messages()) === vec['a'],
        'stopOnFirstFailure stops the declared rules',
    );

    $eager = new Validator(null, dict['name' => '']);
    $eager->field('name', vec[Rules::required()]);
    invariant(
        idx($eager->errors()->messages(), 'name') ===
            vec['The name field is required.'],
        'field() runs Laravel rules',
    );

    $large = new Validator(null, dict['x' => '1e2000']);
    $large->setRules(dict['x' => vec[Rules::numeric(), Rules::max(5)]]);
    try {
        $large->passes();
        invariant_violation('large exponents are refused');
    } catch (\Illuminate\Support\Exceptions\MathException $_) {
    }
    invariant(
        $large->ensureExponentWithinAllowedRangeUsing(
            ($scale, $_attribute, $_value) ==> $scale < 5000,
        )
            ->fails(),
        'the exponent check can be replaced',
    );

    invariant(
        $validator->parseNamedParameters(vec['min_width=10', 'ratio']) ===
            dict['min_width' => '10', 'ratio' => null],
        'named parameters',
    );
}

function validator_extensions(): void {
    $validator = new Validator(null, dict['x' => 3, 'y' => 4, 'z' => 5]);
    $validator->addExtensions(dict[
        'even' => ($_attribute, $value, $_parameters, $_validator) ==>
            $value is int && $value % 2 === 0,
    ]);
    $validator->addDependentExtensions(dict[
        'below' => (
            string $_attribute,
            mixed $value,
            vec<string> $parameters,
            Validator $validator,
        ): bool ==> {
            $other = $validator->getValue($parameters[0]);
            return $value is int && $other is int && $other > $value;
        },
    ]);
    $validator->addImplicitExtensions(dict[
        'always' => ($_attribute, $_value, $_parameters, $_validator) ==> true,
    ]);
    $validator->addDependentExtension(
        'odd',
        ($_attribute, $value, $_parameters, $_validator) ==>
            $value is int && $value % 2 === 1,
    );
    $validator->addReplacers(dict[
        'even' => (
            string $message,
            string $_attribute,
            string $_rule,
            vec<string> $_parameters,
            Validator $_validator,
        ): string ==> Str\replace($message, ':kind', 'even'),
    ]);
    $validator->addReplacer(
        'below',
        ($message, $_attribute, $_rule, $parameters, $_validator) ==>
            Str\replace($message, ':other', $parameters[0]),
    );
    $validator->setCustomMessages(dict[
        'even' => 'The :attribute must be :kind.',
        'below' => 'The :attribute must be below :other.',
    ])
        ->setRules(dict[
            'x' => vec[
                Validator::extension('even'),
                Validator::extension('always'),
            ],
            'y' => vec[
                Validator::extension('below', vec['x']),
                Validator::extension('odd'),
            ],
        ]);
    $errors = $validator->errors()->messages();
    invariant(
        idx($errors, 'x') === vec['The x must be even.'] &&
            C\first(idx($errors, 'y') ?? vec[]) === 'The y must be below x.' &&
            C\count(idx($errors, 'y') ?? vec[]) === 2,
        'extensions and replacers: %s',
        Str\join(Vec\flatten(vec($errors)), ' | '),
    );
}
