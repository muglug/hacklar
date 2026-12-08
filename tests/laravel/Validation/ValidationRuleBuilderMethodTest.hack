namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\{Dict, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HackCompat\Validation\{RuleFields, RuleValue, RuleValues};
use type Illuminate\Contracts\Validation\ParameterizedRule;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, ValidationRuleParser, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationRuleBuilderMethodTest.php.
 *
 * Laravel calls Rule::$method() by name; the Hack port dispatches through
 * the typed helpers below. Rule objects print through __toString(), since
 * Hack has no (string) cast for objects.
 */
final class ValidationRuleBuilderMethodTest extends TestCase {
    const vec<string> CONDITIONAL_METHODS = vec[
        'acceptedIf',
        'declinedIf',
        'missingIf',
        'missingUnless',
        'presentIf',
        'presentUnless',
    ];

    public function testSimpleRuleBuilders(): void {
        self::assertSame('accepted', Rule::accepted());
        self::assertSame('active_url', Rule::activeUrl());
        self::assertSame('base64', Rule::base64());
        self::assertSame('bail', Rule::bail());
        self::assertSame('boolean', Rule::boolean());
        self::assertSame('boolean', Rule::boolean(false));
        self::assertSame('boolean:strict', Rule::boolean(true));
        self::assertSame('declined', Rule::declined());
        self::assertSame('exclude', Rule::exclude());
        self::assertSame('filled', Rule::filled());
        self::assertSame('hex_color', Rule::hexColor());
        self::assertSame('json', Rule::json());
        self::assertSame('list', Rule::list());
        self::assertSame('mac_address', Rule::macAddress());
        self::assertSame('missing', Rule::missing());
        self::assertSame('nullable', Rule::nullable());
        self::assertSame('present', Rule::present());
        self::assertSame('prohibited', Rule::prohibited());
        self::assertSame('required', Rule::required());
        self::assertSame('sometimes', Rule::sometimes());
        self::assertSame('ulid', Rule::ulid());
    }

    public function testConditionalRuleBuilders(): void {
        self::assertSame(
            'accepted_if:user,null',
            Rule::acceptedIf('user', null)->__toString(),
        );
        self::assertSame(
            'declined_if:user,foo',
            Rule::declinedIf('user', 'foo')->__toString(),
        );
        self::assertSame(
            'missing_if:user,24',
            Rule::missingIf('user', 24)->__toString(),
        );
        self::assertSame(
            'missing_unless:user,24.5',
            Rule::missingUnless('user', 24.5)->__toString(),
        );
        self::assertSame(
            'present_if:user,foo',
            Rule::presentIf('user', 'foo')->__toString(),
        );
        self::assertSame(
            'present_unless:user,null',
            Rule::presentUnless('user', null)->__toString(),
        );
        self::assertSame(
            'accepted_if:user,foo,bar',
            Rule::acceptedIf('user', 'foo', 'bar')->__toString(),
        );
        self::assertSame(
            'declined_if:user,false,true',
            Rule::declinedIf('user', false, true)->__toString(),
        );
        self::assertSame(
            'missing_if:user,foo,bar',
            Rule::missingIf('user', vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'missing_unless:user,true,false',
            Rule::missingUnless('user', vec[true, false])->__toString(),
        );
        self::assertSame(
            'present_if:user,foo,bar',
            Rule::presentIf('user', 'foo', 'bar')->__toString(),
        );
        self::assertSame(
            'present_unless:user,null,foo',
            Rule::presentUnless('user', null, 'foo')->__toString(),
        );
    }

    public function testAdditionalRuleBuilders(): void {
        self::assertSame('confirmed', Rule::confirmed()->__toString());
        self::assertSame(
            'confirmed:email_confirmation',
            Rule::confirmed()->customField('email_confirmation')->__toString(),
        );
        self::assertSame(
            'confirmed:0',
            Rule::confirmed()->customField('0')->__toString(),
        );
        self::assertSame(
            'current_password',
            Rule::currentPassword()->__toString(),
        );
        self::assertSame(
            'current_password:api',
            Rule::currentPassword()->guard('api')->__toString(),
        );
        self::assertSame('distinct', Rule::distinct()->__toString());
        self::assertSame(
            'distinct:strict',
            Rule::distinct()->strict()->__toString(),
        );
        self::assertSame(
            'distinct:ignore_case',
            Rule::distinct()->ignoreCase()->__toString(),
        );
        self::assertSame(
            'distinct:strict,ignore_case',
            Rule::distinct()->strict()->ignoreCase()->__toString(),
        );
        self::assertSame(
            'distinct:ignore_case,strict',
            Rule::distinct()->ignoreCase()->strict()->__toString(),
        );
        self::assertSame(
            'distinct:strict,ignore_case',
            Rule::distinct()
                ->strict()
                ->ignoreCase()
                ->strict()
                ->ignoreCase()
                ->__toString(),
        );
        self::assertSame(
            'exclude_with:foo',
            Rule::excludeWith('foo')->__toString(),
        );
        self::assertSame(
            'exclude_without:foo',
            Rule::excludeWithout('foo')->__toString(),
        );
        self::assertSame(
            'exclude_without:foo,bar',
            Rule::excludeWithout('foo', 'bar')->__toString(),
        );
        self::assertSame('in_array:foo', Rule::inArray('foo')->__toString());
        self::assertSame(
            'in_array_keys:foo,bar',
            Rule::inArrayKeys(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'in_array_keys:foo,bar',
            Rule::inArrayKeys('foo', 'bar')->__toString(),
        );
        self::assertSame('ip', Rule::ip()->__toString());
        self::assertSame('ipv4', Rule::ip()->version(4)->__toString());
        self::assertSame('ipv6', Rule::ip()->version(6)->__toString());
        self::assertSame(
            'missing_with:foo,bar',
            Rule::missingWith(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'missing_with:foo,bar',
            Rule::missingWith('foo', 'bar')->__toString(),
        );
        self::assertSame(
            'missing_with_all:foo,bar',
            Rule::missingWithAll(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'present_with:foo,bar',
            Rule::presentWith(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'present_with:foo,bar',
            Rule::presentWith('foo', 'bar')->__toString(),
        );
        self::assertSame(
            'present_with_all:foo,bar',
            Rule::presentWithAll(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'prohibited_if_accepted:foo',
            Rule::prohibitedIfAccepted('foo')->__toString(),
        );
        self::assertSame(
            'prohibited_if_declined:foo',
            Rule::prohibitedIfDeclined('foo')->__toString(),
        );
        self::assertSame(
            'prohibits:foo,bar',
            Rule::prohibits(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'prohibits:foo,bar',
            Rule::prohibits('foo', 'bar')->__toString(),
        );
        self::assertSame('regex:/^foo$/', Rule::regex('/^foo$/')->__toString());
        self::assertSame(
            'not_regex:/^foo$/',
            Rule::notRegex('/^foo$/')->__toString(),
        );
        self::assertSame(
            'required_array_keys:foo,bar',
            Rule::requiredArrayKeys(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'required_array_keys:foo,bar',
            Rule::requiredArrayKeys('foo', 'bar')->__toString(),
        );
        self::assertSame(
            'required_if_accepted:foo',
            Rule::requiredIfAccepted('foo')->__toString(),
        );
        self::assertSame(
            'required_if_declined:foo',
            Rule::requiredIfDeclined('foo')->__toString(),
        );
        self::assertSame(
            'required_with:foo,bar',
            Rule::requiredWith(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'required_with:foo,bar',
            Rule::requiredWith('foo', 'bar')->__toString(),
        );
        self::assertSame(
            'required_with_all:foo,bar',
            Rule::requiredWithAll(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'required_without:foo,bar',
            Rule::requiredWithout(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'required_without_all:foo,bar',
            Rule::requiredWithoutAll(vec['foo', 'bar'])->__toString(),
        );
        self::assertSame(
            'required_without_all:foo,bar',
            Rule::requiredWithoutAll('foo', 'bar')->__toString(),
        );
        self::assertSame(
            'timezone:per_country,US',
            Rule::timezone(vec['per_country', 'US'])->__toString(),
        );
        self::assertSame(
            'url:http,https',
            Rule::url()->protocols(vec['http', 'https'])->__toString(),
        );
        self::assertSame('uuid:4', Rule::uuid()->version(4)->__toString());
        self::assertSame('uuid:0', Rule::uuid()->version(0)->__toString());
        self::assertSame(
            'uuid:nil',
            Rule::uuid()->version('nil')->__toString(),
        );
        self::assertSame(
            'uuid:max',
            Rule::uuid()->version('max')->__toString(),
        );
    }

    <<DataProvider('conditionalRuleParametersProvider')>>
    public function testConditionalRuleParametersArePreserved(
        string $method,
        string $value,
    ): void {
        $rule = self::conditional($method, 'other\\",field', $value);

        self::assertSame(
            vec['other\\",field', $value],
            ValidationRuleParser::parse($rule)[1],
        );
    }

    public function conditionalRuleParametersProvider(
    ): dict<string, (string, string)> {
        $cases = dict[];
        foreach (self::CONDITIONAL_METHODS as $method) {
            foreach (
                vec[
                    'foo,bar',
                    '"quoted"',
                    'foo"bar,baz',
                    'foo|bar',
                    'foo,bar\\',
                    'foo\\",bar',
                    '\\",admin,true',
                    '',
                ] as $value
            ) {
                $cases[$method.': '.$value] = tuple($method, $value);
            }
        }
        return $cases;
    }

    public function testConditionalRulesValidateEscapedValues(): void {
        $translator = self::translator();

        foreach (
            vec[
                tuple(
                    'acceptedIf',
                    dict['other' => 'foo,bar', 'field' => false],
                ),
                tuple(
                    'declinedIf',
                    dict['other' => 'foo,bar', 'field' => true],
                ),
                tuple(
                    'missingIf',
                    dict['other' => 'foo,bar', 'field' => 'value'],
                ),
                tuple(
                    'missingUnless',
                    dict['other' => 'foo', 'field' => 'value'],
                ),
                tuple('presentIf', dict['other' => 'foo,bar']),
                tuple('presentUnless', dict['other' => 'foo']),
            ] as list($method, $data)
        ) {
            $validator = new Validator(
                $translator,
                $data,
                dict[
                    'field' =>
                        vec[self::conditional($method, 'other', 'foo,bar')],
                ],
            );

            self::assertFalse($validator->passes(), $method);
        }
    }

    <<DataProvider('conditionalRuleParametersProvider')>>
    public function testConditionalRuleParametersCannotBypassValidation(
        string $method,
        string $value,
    ): void {
        $translator = self::translator();
        $rule = self::conditional($method, 'other', $value);
        $data = dict['other' => $value];

        if (!Str\starts_with($method, 'present')) {
            $data['field'] = $method === 'acceptedIf'
                ? false
                : ($method === 'declinedIf' ? true : 'value');
        }

        $unless = Str\ends_with($method, 'Unless');
        foreach (
            vec[$rule, vec[$rule], vec[Rule::when(true, vec[$rule])]] as $rules
        ) {
            self::assertSame(
                $unless,
                (new Validator($translator, $data, dict['field' => $rules]))
                    ->passes(),
            );

            $differentData =
                Dict\merge($data, dict['other' => 'different:'.$value]);

            self::assertSame(
                !$unless,
                (
                    new Validator(
                        $translator,
                        $differentData,
                        dict['field' => $rules],
                    )
                )
                    ->passes(),
            );
        }
    }

    public function testConditionalRuleParametersArePreservedForWildcardAndNestedRules(
    ): void {
        $translator = self::translator();
        $value = 'foo\\",bar';
        $data = dict['items' => vec[dict['other' => $value, 'terms' => false]]];
        $rule = Rule::acceptedIf('items.*.other', $value);

        foreach (vec[$rule, vec[$rule]] as $rules) {
            $validator = new Validator(
                $translator,
                $data,
                dict['items.*.terms' => $rules],
            );

            self::assertFalse($validator->passes());
            self::assertSame(
                dict['items.0.terms' => vec['validation.accepted_if']],
                $validator->errors()->toArray(),
            );
        }

        $validator = new Validator(
            $translator,
            $data,
            dict[
                'items.*.terms' =>
                    Rule::forEach(($_, $_, $_, $_) ==> vec[$rule]),
            ],
        );
        self::assertFalse($validator->passes());
        self::assertSame(
            dict['items.0.terms' => vec['validation.accepted_if']],
            $validator->errors()->toArray(),
        );
    }

    public function testFieldAndKeyParametersAreEscaped(): void {
        foreach (
            vec[
                'excludeWithout',
                'inArrayKeys',
                'missingWith',
                'missingWithAll',
                'presentWith',
                'presentWithAll',
                'prohibits',
                'requiredArrayKeys',
                'requiredWith',
                'requiredWithAll',
                'requiredWithout',
                'requiredWithoutAll',
            ] as $method
        ) {
            $parameters = vec['foo,bar', '"quoted"', 'foo,bar\\', 'foo\\",bar'];

            self::assertSame(
                $parameters,
                ValidationRuleParser::parse(
                    self::fields($method, $parameters),
                )[1],
            );
            self::assertSame(
                $parameters,
                ValidationRuleParser::parse(
                    self::fields(
                        $method,
                        $parameters[0],
                        ...Vec\drop($parameters, 1)
                    ),
                )[1],
            );
        }

        foreach (
            vec[
                'excludeWith',
                'inArray',
                'prohibitedIfAccepted',
                'prohibitedIfDeclined',
                'requiredIfAccepted',
                'requiredIfDeclined',
            ] as $method
        ) {
            self::assertSame(
                vec['foo\\",bar'],
                ValidationRuleParser::parse(
                    self::field($method, 'foo\\",bar'),
                )[1],
            );
        }

        self::assertSame(
            vec['foo\\",bar'],
            ValidationRuleParser::parse(
                Rule::confirmed()->customField('foo\\",bar'),
            )[1],
        );
        self::assertSame(
            vec['foo\\",bar'],
            ValidationRuleParser::parse(
                Rule::currentPassword()->guard('foo\\",bar'),
            )[1],
        );
    }

    public function testArrayKeyRulesValidateEscapedKeys(): void {
        $translator = self::translator();

        foreach (vec['requiredArrayKeys', 'inArrayKeys'] as $method) {
            foreach (vec['foo,bar', 'foo,bar\\', 'foo\\",bar'] as $key) {
                $rules =
                    dict['settings' => vec[self::fields($method, vec[$key])]];

                self::assertTrue(
                    (
                        new Validator(
                            $translator,
                            dict['settings' => dict[$key => 1]],
                            $rules,
                        )
                    )
                        ->passes(),
                );
                self::assertFalse(
                    (
                        new Validator(
                            $translator,
                            dict['settings' => dict['foo' => 1, 'bar' => 1]],
                            $rules,
                        )
                    )->passes(),
                );
            }
        }
    }

    public function testAssociativeRuleParametersAreNormalized(): void {
        self::assertSame(
            vec['other', 'foo,bar'],
            ValidationRuleParser::parse(
                Rule::acceptedIf('other', dict['value' => 'foo,bar']),
            )[1],
        );
        self::assertSame(
            vec['foo,bar'],
            ValidationRuleParser::parse(
                Rule::requiredWith(dict['field' => 'foo,bar']),
            )[1],
        );
        self::assertSame(
            vec['foo,bar'],
            ValidationRuleParser::parse(
                Rule::requiredArrayKeys(dict['key' => 'foo,bar']),
            )[1],
        );
    }

    public function testConditionalRulesPreserveScalarSemantics(): void {
        $translator = self::translator();

        foreach (self::CONDITIONAL_METHODS as $method) {
            self::assertSame(
                vec['other', 'true', 'false', 'null', '1', '1.5'],
                ValidationRuleParser::parse(
                    self::conditional(
                        $method,
                        'other',
                        vec[true, false, null, 1, 1.5],
                    ),
                )[1],
            );
        }

        foreach (vec[true, false, null, 1, 1.5] as $value) {
            self::assertFalse(
                (
                    new Validator(
                        $translator,
                        dict['other' => $value, 'terms' => false],
                        dict['terms' => vec[Rule::acceptedIf('other', $value)]],
                    )
                )->passes(),
            );
        }
    }

    public function testDistinctRulesValidateCombinedOptions(): void {
        $translator = self::translator();

        foreach (
            vec[
                Rule::distinct()->strict()->ignoreCase(),
                Rule::distinct()->ignoreCase()->strict(),
            ] as $rule
        ) {
            $rules = dict['items.*' => vec[$rule]];

            self::assertTrue(
                (
                    new Validator(
                        $translator,
                        dict['items' => vec[1, true]],
                        $rules,
                    )
                )
                    ->passes(),
            );
            self::assertFalse(
                (
                    new Validator(
                        $translator,
                        dict['items' => vec['foo', 'FOO']],
                        $rules,
                    )
                )
                    ->passes(),
            );
            self::assertFalse(
                (new Validator($translator, dict['items' => vec[1, 1]], $rules))
                    ->passes(),
            );
        }
    }

    public function testConfirmedRuleValidatesZeroField(): void {
        $translator = self::translator();
        $rules = dict['password' => vec[Rule::confirmed()->customField('0')]];

        self::assertTrue(
            (
                new Validator(
                    $translator,
                    dict['password' => 'secret', '0' => 'secret'],
                    $rules,
                )
            )
                ->passes(),
        );
        self::assertFalse(
            (
                new Validator(
                    $translator,
                    dict['password' => 'secret', '0' => 'different'],
                    $rules,
                )
            )->passes(),
        );
    }

    public function testBooleanRuleValidatesStrictly(): void {
        $translator = self::translator();

        foreach (vec[true, false, 0, 1, '0', '1'] as $value) {
            $data = dict['field' => $value];

            self::assertTrue(
                (
                    new Validator(
                        $translator,
                        $data,
                        dict['field' => vec[Rule::boolean()]],
                    )
                )
                    ->passes(),
            );
            self::assertSame(
                $value is bool,
                (
                    new Validator(
                        $translator,
                        $data,
                        dict['field' => vec[Rule::boolean(true)]],
                    )
                )
                    ->passes(),
            );
        }
    }

    private static function translator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }

    // Laravel's Rule::$method() for the conditional builders.
    private static function conditional(
        string $method,
        string $field,
        RuleValues $values,
        RuleValue ...$rest
    ): ParameterizedRule {
        switch ($method) {
            case 'acceptedIf':
                return Rule::acceptedIf($field, $values, ...$rest);
            case 'declinedIf':
                return Rule::declinedIf($field, $values, ...$rest);
            case 'missingIf':
                return Rule::missingIf($field, $values, ...$rest);
            case 'missingUnless':
                return Rule::missingUnless($field, $values, ...$rest);
            case 'presentIf':
                return Rule::presentIf($field, $values, ...$rest);
            default:
                return Rule::presentUnless($field, $values, ...$rest);
        }
    }

    // Laravel's Rule::$method() for the field and key list builders.
    private static function fields(
        string $method,
        RuleFields $fields,
        string ...$rest
    ): ParameterizedRule {
        switch ($method) {
            case 'excludeWithout':
                return Rule::excludeWithout($fields, ...$rest);
            case 'inArrayKeys':
                return Rule::inArrayKeys($fields, ...$rest);
            case 'missingWith':
                return Rule::missingWith($fields, ...$rest);
            case 'missingWithAll':
                return Rule::missingWithAll($fields, ...$rest);
            case 'presentWith':
                return Rule::presentWith($fields, ...$rest);
            case 'presentWithAll':
                return Rule::presentWithAll($fields, ...$rest);
            case 'prohibits':
                return Rule::prohibits($fields, ...$rest);
            case 'requiredArrayKeys':
                return Rule::requiredArrayKeys($fields, ...$rest);
            case 'requiredWith':
                return Rule::requiredWith($fields, ...$rest);
            case 'requiredWithAll':
                return Rule::requiredWithAll($fields, ...$rest);
            case 'requiredWithout':
                return Rule::requiredWithout($fields, ...$rest);
            default:
                return Rule::requiredWithoutAll($fields, ...$rest);
        }
    }

    // Laravel's Rule::$method() for the single field builders.
    private static function field(
        string $method,
        string $field,
    ): ParameterizedRule {
        switch ($method) {
            case 'excludeWith':
                return Rule::excludeWith($field);
            case 'inArray':
                return Rule::inArray($field);
            case 'prohibitedIfAccepted':
                return Rule::prohibitedIfAccepted($field);
            case 'prohibitedIfDeclined':
                return Rule::prohibitedIfDeclined($field);
            case 'requiredIfAccepted':
                return Rule::requiredIfAccepted($field);
            default:
                return Rule::requiredIfDeclined($field);
        }
    }
}

<<__EntryPoint>>
async function laravel_validation_rule_builder_method_test(): Awaitable<void> {
    await (new ValidationRuleBuilderMethodTest())->run();
}
