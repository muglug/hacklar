namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{NestedRuleSet, Rule, RuleSet, Validator};

enum ValidationAnyOfRuleTestTaggedUnionDiscriminatorType: string {
    EMAIL = 'email';
    URL = 'url';
}

/**
 * Port of laravel/framework tests/Validation/ValidationAnyOfRuleTest.php.
 *
 * The container-bound translator becomes a Translator over an ArrayLoader,
 * and the rule sets built in setUp() are methods.
 */
final class ValidationAnyOfRuleTest extends TestCase {
    public function testBasicValidation(): void {
        $rule = Rule::anyOf(vec[
            vec['required', 'uuid:4'],
            vec['required', 'email'],
        ]);
        $idRule = dict['id' => $rule];
        $requiredIdRule = dict['id' => vec['required', $rule]];

        $validator = new Validator(
            self::trans(),
            dict['id' => 'taylor@laravel.com'],
            $idRule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict[], $idRule);
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict[], $requiredIdRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['id' => '3c8ff5cb-4bc1-457b-a477-1833c477b254'],
            $idRule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => null], $idRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => ''], $idRule);
        self::assertTrue($validator->passes());

        $validator =
            new Validator(self::trans(), dict['id' => ''], $requiredIdRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => 'abc'], $idRule);
        self::assertFalse($validator->passes());
    }

    public function testBasicStringValidation(): void {
        $rule = Rule::anyOf(vec[
            'required|uuid:4',
            'required|email',
        ]);
        $idRule = dict['id' => $rule];
        $requiredIdRule = dict['id' => vec['required', $rule]];

        $validator = new Validator(
            self::trans(),
            dict['id' => 'test@example.com'],
            $idRule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict[], $idRule);
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict[], $requiredIdRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['id' => '3c8ff5cb-4bc1-457b-a477-1833c477b254'],
            $idRule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => null], $idRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => ''], $idRule);
        self::assertTrue($validator->passes());

        $validator =
            new Validator(self::trans(), dict['id' => ''], $requiredIdRule);
        self::assertFalse($validator->passes());

        $validator = new Validator(self::trans(), dict['id' => 'abc'], $idRule);
        self::assertFalse($validator->passes());
    }

    public function testAssociativeArrayValueAgainstPlainRules(): void {
        $rule = Rule::anyOf(vec[
            vec['string', 'email'],
            vec['string', 'alpha_dash', 'min:6'],
        ]);

        $validator = new Validator(
            self::trans(),
            dict['username' => dict['x' => 1]],
            dict['username' => vec['required', $rule]],
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['username' => 'taylor@laravel.com'],
            dict['username' => vec['required', $rule]],
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['data' => dict['x' => 1]],
            dict['data' => Rule::anyOf(vec['string', 'array'])],
        );
        self::assertTrue($validator->passes());
    }

    public function testTaggedUnionObjects(): void {
        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' =>
                        ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::EMAIL,
                    'email' => 'taylor@laravel.com',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' =>
                        ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::EMAIL,
                    'email' => 'invalid-email',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' =>
                        ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::URL,
                    'url' => 'http://laravel.com',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' =>
                        ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::URL,
                    'url' => 'not-a-url',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' =>
                        ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::EMAIL,
                    'url' =>
                        'url-should-not-be-present-with-email-discriminator',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'data' => dict[
                    'type' => 'doesnt-exist',
                    'email' => 'taylor@laravel.com',
                ],
            ],
            dict['data' => Rule::anyOf(self::taggedUnionRules())],
        );
        self::assertFalse($validator->passes());
    }

    public function testNestedValidation(): void {
        $validator = new Validator(
            self::trans(),
            dict[
                'user' => dict[
                    'identifier' => 1,
                    'properties' => dict[
                        'name' => 'Taylor',
                        'surname' => 'Otwell',
                    ],
                ],
            ],
            self::nestedRules(),
        );
        self::assertTrue($validator->passes());
        $validator->setRules(self::dotNotationNestedRules());
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'user' => dict[
                    'identifier' => 'taylor@laravel.com',
                    'properties' => dict[
                        'bio' => 'biography',
                        'name' => 'Taylor',
                        'surname' => 'Otwell',
                    ],
                ],
            ],
            self::nestedRules(),
        );
        self::assertTrue($validator->passes());
        $validator->setRules(self::dotNotationNestedRules());
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'user' => dict[
                    'identifier' => 'taylor@laravel.com',
                    'properties' => dict[
                        'name' => null,
                        'surname' => 'Otwell',
                    ],
                ],
            ],
            self::nestedRules(),
        );
        self::assertFalse($validator->passes());
        $validator->setRules(self::dotNotationNestedRules());
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'user' => dict[
                    'properties' => dict[
                        'name' => 'Taylor',
                        'surname' => 'Otwell',
                    ],
                ],
            ],
            self::nestedRules(),
        );
        self::assertFalse($validator->passes());
        $validator->setRules(self::dotNotationNestedRules());
        self::assertFalse($validator->passes());
    }

    public function testStarRuleSimple(): void {
        $rule = dict[
            'persons.*.age' => vec['required', Rule::anyOf(vec[
                vec['min:10'],
                vec['integer'],
            ])],
        ];

        $validator = new Validator(
            self::trans(),
            dict[
                'persons' => vec[
                    dict['age' => 12],
                    dict['age' => 'foobar'],
                ],
            ],
            $rule,
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'persons' => vec[
                    dict['age' => 'foobarbazqux'],
                    dict['month' => 12],
                ],
            ],
            $rule,
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'persons' => vec[
                    dict['age' => 12],
                    dict['age' => 'foobarbazqux'],
                ],
            ],
            $rule,
        );
        self::assertTrue($validator->passes());
    }

    public function testStarRuleNested(): void {
        $rule = dict[
            'persons.*.birth' => vec['required', Rule::anyOf(vec[
                dict['year' => 'required|integer'],
                'required|min:10',
            ])],
        ];

        $validator = new Validator(
            self::trans(),
            dict['persons' => vec[dict['age' => dict['year' => 12]]]],
            $rule,
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['persons' => vec[dict['birth' => dict['month' => 12]]]],
            $rule,
        );
        self::assertFalse($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict['persons' => vec[dict['birth' => dict['year' => 12]]]],
            $rule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'persons' => vec[
                    dict['birth' => 'foobarbazqux'],
                    dict['birth' => dict['year' => 12]],
                ],
            ],
            $rule,
        );
        self::assertTrue($validator->passes());

        $validator = new Validator(
            self::trans(),
            dict[
                'persons' => vec[
                    dict['birth' => 'foobar'],
                    dict['birth' => dict['year' => 12]],
                ],
            ],
            $rule,
        );
        self::assertFalse($validator->passes());
    }

    public function testCustomMessageUsingDotNotationAndFqcnWorks(): void {
        $v = new Validator(
            self::trans(),
            dict[
                'string' => 123,
                'string_fqcn' => 456,
            ],
            dict[
                'string' => Rule::anyOf(vec['string']),
                'string_fqcn' => Rule::anyOf(vec['string']),
            ],
            dict[
                'string.any_of' =>
                    'Please choose a valid string (dot notation)',
                'string_fqcn.Illuminate\\Validation\\Rules\\AnyOf' =>
                    'Please choose a valid string (fqcn)',
            ],
        );

        self::assertTrue($v->fails());

        self::assertSame(
            vec[
                'Please choose a valid string (dot notation)',
                'Please choose a valid string (fqcn)',
            ],
            $v->messages()->all(),
        );
    }

    private static function taggedUnionRules(): vec<NestedRuleSet> {
        return vec[
            dict[
                'type' => vec['required', Rule::in(vec[
                    ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::EMAIL,
                ])],
                'email' => vec['required', 'email:rfc'],
            ],
            dict[
                'type' => vec['required', Rule::in(vec[
                    ValidationAnyOfRuleTestTaggedUnionDiscriminatorType::URL,
                ])],
                'url' => vec['required', 'url:http,https'],
            ],
        ];
    }

    // Using AnyOf as nesting feature.
    private static function nestedRules(): dict<string, RuleSet> {
        return dict[
            'user' => Rule::anyOf(vec[
                dict[
                    'identifier' => vec['required', Rule::anyOf(vec[
                        'email:rfc',
                        'integer',
                    ])],
                    'properties' => vec['required', Rule::anyOf(vec[
                        dict[
                            'bio' => 'nullable',
                            'name' => 'required',
                            'surname' => 'required',
                        ],
                    ])],
                ],
            ]),
        ];
    }

    private static function dotNotationNestedRules(): dict<string, RuleSet> {
        return dict[
            'user.identifier' => vec['required', Rule::anyOf(vec[
                'email:rfc',
                'integer',
            ])],
            'user.properties.bio' => 'nullable',
            'user.properties.name' => 'required',
            'user.properties.surname' => 'required',
        ];
    }

    private static function trans(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

<<__EntryPoint>>
async function laravel_validation_any_of_rule_test(): Awaitable<void> {
    await (new ValidationAnyOfRuleTest())->run();
}
