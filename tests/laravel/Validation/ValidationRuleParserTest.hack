namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Validation\ParameterizedRule;
use type Illuminate\Support\Fluent;
use type Illuminate\Validation\{Rule, ValidationRuleParser};

// The anonymous ParameterizedRule of testParameterizedRulesAreNotStringified.
final class ValidationRuleParserTestParameterizedRule
    implements ParameterizedRule {
    // Get the rule name followed by its parameters.
    public function toArray(): vec<string> {
        return vec['accepted_if', 'other', 'foo\\",bar'];
    }

    // Reject serialization to verify the structured parsing path.
    public function __toString(): string {
        throw new \LogicException('This rule must not be stringified.');
    }
}

/**
 * Port of laravel/framework tests/Validation/ValidationRuleParserTest.php.
 *
 * explode() returns a shape with 'rules' and 'implicitAttributes' in place
 * of Laravel's stdClass. Rule::forEach() callbacks take all four
 * parameters and condition closures take the Fluent data, as Hack lambdas
 * take exactly their declared parameters. Left out: the 'state' and 'zip'
 * cases of testConditionalRulesAreProperlyExpandedAndFiltered, whose
 * Rule::when() takes a closure returning the rules; a closure in a Hack
 * rule list is a rule over the value, so ConditionalRules takes the rules
 * directly.
 */
final class ValidationRuleParserTest extends TestCase {
    // Test that parameterized rules are prepared without being stringified.
    public function testParameterizedRulesAreNotStringified(): void {
        $rule = new ValidationRuleParserTestParameterizedRule();

        $parser = new ValidationRuleParser(dict[]);

        self::assertSame(
            dict['field' => vec[$rule]],
            $parser->explode(dict['field' => $rule])['rules'],
        );
        self::assertSame(
            dict['field' => vec[$rule]],
            $parser->explode(dict['field' => vec[$rule]])['rules'],
        );
        self::assertSame(
            tuple('AcceptedIf', vec['other', 'foo\\",bar']),
            ValidationRuleParser::parse($rule),
        );
    }

    public function testConditionalRulesAreProperlyExpandedAndFiltered(): void {
        $isAdmin = true;

        $rules = ValidationRuleParser::filterConditionalRules(dict[
            'name' => Rule::when($isAdmin, vec['required', 'min:2']),
            'email' => Rule::unless($isAdmin, vec['required', 'min:2']),
            'password' => Rule::when($isAdmin, 'required|min:2'),
            'username' => vec['required', Rule::when($isAdmin, vec['min:2'])],
            'address' => vec['required', Rule::unless($isAdmin, vec['min:2'])],
            'city' => vec['required', Rule::when(
                (Fluent $_input) ==> {
                    return true;
                },
                vec['min:2'],
            )],
            'when_cb_true' =>
                Rule::when($_ ==> true, vec['required'], vec['nullable']),
            'when_cb_false' =>
                Rule::when($_ ==> false, vec['required'], vec['nullable']),
            'unless_cb_true' =>
                Rule::unless($_ ==> true, vec['required'], vec['nullable']),
            'unless_cb_false' =>
                Rule::unless($_ ==> false, vec['required'], vec['nullable']),
        ]);

        self::assertEquals(
            dict[
                'name' => vec['required', 'min:2'],
                'email' => vec[],
                'password' => vec['required', 'min:2'],
                'username' => vec['required', 'min:2'],
                'address' => vec['required'],
                'city' => vec['required', 'min:2'],
                'when_cb_true' => vec['required'],
                'when_cb_false' => vec['nullable'],
                'unless_cb_true' => vec['nullable'],
                'unless_cb_false' => vec['required'],
            ],
            $rules,
        );
    }

    public function testEmptyRulesArePreserved(): void {
        $isAdmin = true;

        $rules = ValidationRuleParser::filterConditionalRules(dict[
            'name' => vec[],
            'email' => '',
            'password' => Rule::when($isAdmin, 'required|min:2'),
            'gender' => Rule::unless($isAdmin, 'required'),
        ]);

        self::assertEquals(
            dict[
                'name' => vec[],
                'email' => '',
                'password' => vec['required', 'min:2'],
                'gender' => vec[],
            ],
            $rules,
        );
    }

    public function testEmptyRulesCanBeExploded(): void {
        $parser = new ValidationRuleParser(dict['foo' => 'bar']);

        self::assertSame(
            shape(
                'rules' => dict['foo' => vec[]],
                'implicitAttributes' => dict[],
            ),
            $parser->explode(dict['foo' => vec[]]),
        );
    }

    public function testConditionalRulesWithDefault(): void {
        $isAdmin = true;

        $rules = ValidationRuleParser::filterConditionalRules(dict[
            'name' => Rule::when(
                $isAdmin,
                vec['required', 'min:2'],
                vec['string', 'max:10'],
            ),
            'email' => Rule::unless(
                $isAdmin,
                vec['required', 'min:2'],
                vec['string', 'max:10'],
            ),
            'password' =>
                Rule::unless($isAdmin, 'required|min:2', 'string|max:10'),
            'username' => vec[
                'required',
                Rule::when($isAdmin, vec['min:2'], vec['string', 'max:10']),
            ],
            'address' => vec[
                'required',
                Rule::unless($isAdmin, vec['min:2'], vec['string', 'max:10']),
            ],
        ]);

        self::assertEquals(
            dict[
                'name' => vec['required', 'min:2'],
                'email' => vec['string', 'max:10'],
                'password' => vec['string', 'max:10'],
                'username' => vec['required', 'min:2'],
                'address' => vec['required', 'string', 'max:10'],
            ],
            $rules,
        );
    }

    public function testEmptyConditionalRulesArePreserved(): void {
        $isAdmin = true;

        $rules = ValidationRuleParser::filterConditionalRules(dict[
            'name' => Rule::when($isAdmin, '', vec['string', 'max:10']),
            'email' => Rule::unless($isAdmin, vec['required', 'min:2']),
            'password' =>
                Rule::unless($isAdmin, 'required|min:2', 'string|max:10'),
        ]);

        self::assertEquals(
            dict[
                'name' => vec[],
                'email' => vec[],
                'password' => vec['string', 'max:10'],
            ],
            $rules,
        );
    }

    public function testExplodeFailsParsingSingleRegexRuleContainingPipe(
    ): void {
        $data = dict['items' => vec[dict['type' => 'foo']]];

        $exploded = (new ValidationRuleParser($data))->explode(
            dict['items.*.type' => 'regex:/^(foo|bar)$/i'],
        );
        $type = $exploded['rules']['items.0.type'] ?? vec[];

        self::assertSame('regex:/^(foo', $type[0]);
        self::assertSame('bar)$/i', $type[1]);
    }

    public function testExplodeProperlyParsesSingleRegexRuleNotContainingPipe(
    ): void {
        $data = dict['items' => vec[dict['type' => 'foo']]];

        $exploded = (new ValidationRuleParser($data))->explode(
            dict['items.*.type' => 'regex:/^[\d\-]*$/|max:20'],
        );
        $type = $exploded['rules']['items.0.type'] ?? vec[];

        self::assertSame('regex:/^[\d\-]*$/', $type[0]);
        self::assertSame('max:20', $type[1]);
    }

    public function testExplodeProperlyParsesRegexWithArrayOfRules(): void {
        $data = dict['items' => vec[dict['type' => 'foo']]];

        $exploded = (new ValidationRuleParser($data))->explode(
            dict['items.*.type' => vec['in:foo', 'regex:/^(foo|bar)$/i']],
        );
        $type = $exploded['rules']['items.0.type'] ?? vec[];

        self::assertSame('in:foo', $type[0]);
        self::assertSame('regex:/^(foo|bar)$/i', $type[1]);
    }

    public function testExplodeProperlyParsesRegexThatDoesNotContainPipe(
    ): void {
        $data = dict['items' => vec[dict['type' => 'foo']]];

        $exploded = (new ValidationRuleParser($data))->explode(
            dict['items.*.type' => 'in:foo|regex:/^(bar)$/i'],
        );
        $type = $exploded['rules']['items.0.type'] ?? vec[];

        self::assertSame('in:foo', $type[0]);
        self::assertSame('regex:/^(bar)$/i', $type[1]);
    }

    public function testExplodeFailsParsingRegexWithOtherRulesInSingleString(
    ): void {
        $data = dict['items' => vec[dict['type' => 'foo']]];

        $exploded = (new ValidationRuleParser($data))->explode(
            dict['items.*.type' => 'in:foo|regex:/^(foo|bar)$/i'],
        );
        $type = $exploded['rules']['items.0.type'] ?? vec[];

        self::assertSame('in:foo', $type[0]);
        self::assertSame('regex:/^(foo', $type[1]);
        self::assertSame('bar)$/i', $type[2]);
    }

    public function testExplodeGeneratesNestedRules(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'users' => vec[
                    dict[
                        'name' => 'Taylor Otwell',
                        'email' => 'taylor@laravel.com',
                    ],
                ],
            ])
        );

        $results = $parser->explode(dict[
            'users.*.name' => Rule::forEach(
                ($value, $attribute, $data, $context) ==> {
                    self::assertSame('Taylor Otwell', $value);
                    self::assertSame('users.0.name', $attribute);
                    self::assertSame(
                        'Taylor Otwell',
                        ($data as KeyedContainer<_, _>)['users.0.name'],
                    );
                    self::assertEquals(
                        dict[
                            'name' => 'Taylor Otwell',
                            'email' => 'taylor@laravel.com',
                        ],
                        $context,
                    );

                    return vec[Rule::requiredIf(true)];
                },
            ),
        ]);

        self::assertEquals(
            dict['users.0.name' => vec['required']],
            $results['rules'],
        );
        self::assertEquals(
            dict['users.*.name' => vec['users.0.name']],
            $results['implicitAttributes'],
        );
    }

    public function testExplodeGeneratesNestedRulesForNonNestedData(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'name' => 'Taylor Otwell',
                'email' => 'taylor@laravel.com',
            ])
        );

        $results = $parser->explode(dict[
            'name' => Rule::forEach(($value, $attribute, $data, $context) ==> {
                self::assertSame('Taylor Otwell', $value);
                self::assertSame('name', $attribute);
                self::assertEquals(
                    dict[
                        'name' => 'Taylor Otwell',
                        'email' => 'taylor@laravel.com',
                    ],
                    $data,
                );
                self::assertEquals(
                    dict[
                        'name' => 'Taylor Otwell',
                        'email' => 'taylor@laravel.com',
                    ],
                    $context,
                );

                return 'required';
            }),
        ]);

        self::assertEquals(dict['name' => vec['required']], $results['rules']);
        self::assertSame(dict[], $results['implicitAttributes']);
    }

    public function testExplodeHandlesForwardSlashesInWildcardRule(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'redirects' => dict[
                    'directory/subdirectory/file' => vec[
                        'directory/subdirectory/redirectedfile',
                    ],
                ],
            ])
        );

        $results = $parser->explode(dict[
            'redirects.directory/subdirectory/file.*' => 'string',
        ]);

        self::assertEquals(
            dict[
                'redirects.directory/subdirectory/file.0' => vec['string'],
            ],
            $results['rules'],
        );
        self::assertEquals(
            dict[
                'redirects.directory/subdirectory/file.*' => vec[
                    'redirects.directory/subdirectory/file.0',
                ],
            ],
            $results['implicitAttributes'],
        );
    }

    public function testExplodeHandlesArraysOfNestedRules(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'users' => vec[
                    dict['name' => 'Taylor Otwell'],
                    dict['name' => 'Abigail Otwell'],
                ],
            ])
        );

        $results = $parser->explode(dict[
            'users.*.name' => Rule::forEach((
                $value,
                $_attribute,
                $data,
                $_,
            ) ==> {
                self::assertEquals(
                    dict[
                        'users.0.name' => 'Taylor Otwell',
                        'users.1.name' => 'Abigail Otwell',
                    ],
                    $data,
                );

                return vec[
                    Rule::requiredIf(true),
                    $value === 'Taylor Otwell'
                        ? Rule::in('taylor')
                        : Rule::in('abigail'),
                ];
            }),
        ]);

        self::assertEquals(
            dict[
                'users.0.name' => vec['required', 'in:"taylor"'],
                'users.1.name' => vec['required', 'in:"abigail"'],
            ],
            $results['rules'],
        );

        self::assertEquals(
            dict[
                'users.*.name' => vec[
                    'users.0.name',
                    'users.1.name',
                ],
            ],
            $results['implicitAttributes'],
        );
    }

    public function testExplodeHandlesRecursivelyNestedRules(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'users' => vec[dict['name' => 'Taylor Otwell']],
            ])
        );

        $results = $parser->explode(dict[
            'users.*.name' => Rule::forEach((
                $value,
                $attribute,
                $data,
                $_,
            ) ==> {
                self::assertSame('Taylor Otwell', $value);
                self::assertSame('users.0.name', $attribute);
                self::assertEquals(
                    dict['users.0.name' => 'Taylor Otwell'],
                    $data,
                );

                return Rule::forEach(($value, $attribute, $data, $_) ==> {
                    self::assertNull($value);
                    self::assertSame('users.0.name', $attribute);
                    self::assertEquals(
                        dict['users.0.name' => 'Taylor Otwell'],
                        $data,
                    );

                    return Rule::forEach(($value, $attribute, $data, $_) ==> {
                        self::assertNull($value);
                        self::assertSame('users.0.name', $attribute);
                        self::assertEquals(
                            dict['users.0.name' => 'Taylor Otwell'],
                            $data,
                        );

                        return vec[Rule::requiredIf(true)];
                    });
                });
            }),
        ]);

        self::assertEquals(
            dict['users.0.name' => vec['required']],
            $results['rules'],
        );
        self::assertEquals(
            dict['users.*.name' => vec['users.0.name']],
            $results['implicitAttributes'],
        );
    }

    public function testExplodeHandlesSegmentingNestedRules(): void {
        $parser = (
            new ValidationRuleParser(dict[
                'items' => vec[
                    dict['discounts' => vec[dict['id' => 1], dict['id' => 2]]],
                    dict['discounts' => vec[dict['id' => 1], dict['id' => 2]]],
                ],
            ])
        );

        $rules = dict[
            'items.*' => Rule::forEach(($_, $_, $_, $_) ==> {
                return dict['discounts.*.id' => 'distinct'];
            }),
        ];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict[
                'items.0.discounts.0.id' => vec['distinct'],
                'items.0.discounts.1.id' => vec['distinct'],
                'items.1.discounts.0.id' => vec['distinct'],
                'items.1.discounts.1.id' => vec['distinct'],
            ],
            $results['rules'],
        );

        self::assertEquals(
            dict[
                'items.1.discounts.*.id' => vec[
                    'items.1.discounts.0.id',
                    'items.1.discounts.1.id',
                ],
                'items.0.discounts.*.id' => vec[
                    'items.0.discounts.0.id',
                    'items.0.discounts.1.id',
                ],
                'items.*' => vec[
                    'items.0',
                    'items.1',
                ],
            ],
            $results['implicitAttributes'],
        );
    }

    public function testExplodeHandlesStringDateRule(): void {
        $parser = (new ValidationRuleParser(dict['date' => '2021-01-01']));

        $rules = dict['date' => 'date|date_format:Y-m-d'];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict['date' => vec['date', 'date_format:Y-m-d']],
            $results['rules'],
        );
    }

    public function testExplodeHandlesDateRule(): void {
        $parser = (new ValidationRuleParser(dict['date' => '2021-01-01']));

        $rules = dict['date' => Rule::date()];

        $results = $parser->explode($rules);

        self::assertEquals(dict['date' => vec['date']], $results['rules']);
    }

    public function testExplodeHandlesDateRuleWithAdditionalRules(): void {
        $parser = (new ValidationRuleParser(dict['date' => '2021-01-01']));

        $rules = dict['date' => Rule::date()->after('today')];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict['date' => vec['date', 'after:today']],
            $results['rules'],
        );
    }

    public function testExplodeHandlesNumericStringRule(): void {
        $parser = (new ValidationRuleParser(dict['number' => 42]));

        $rules = dict['number' => 'numeric|max:100'];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict['number' => vec['numeric', 'max:100']],
            $results['rules'],
        );
    }

    public function testExplodeHandlesNumericRule(): void {
        $parser = (new ValidationRuleParser(dict['number' => 42]));

        $rules = dict['number' => Rule::numeric()];

        $results = $parser->explode($rules);

        self::assertEquals(dict['number' => vec['numeric']], $results['rules']);
    }

    public function testExplodeHandlesNumericRuleWithAdditionalRules(): void {
        $parser = (new ValidationRuleParser(dict['number' => 42]));

        $rules = dict['number' => Rule::numeric()->max(100)];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict['number' => vec['numeric', 'max:100']],
            $results['rules'],
        );
    }

    public function testExplodeHandlesArrayRuleWithAdditionalRules(): void {
        $parser = (new ValidationRuleParser(dict['items' => vec['foo']]));

        $rules = dict['items' => Rule::array()->min(1)->max(5)];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict['items' => vec['array', 'min:1', 'max:5']],
            $results['rules'],
        );
    }

    public function testExplodeHandlesArrayRuleWithAdditionalRulesInAnArray(
    ): void {
        $parser = (
            new ValidationRuleParser(dict['items' => dict['key_1' => 'foo']])
        );

        $rules = dict[
            'items' => vec[
                'required',
                Rule::array(vec['key_1', 'key_2'])->between(1, 2),
            ],
        ];

        $results = $parser->explode($rules);

        self::assertEquals(
            dict[
                'items' => vec['required', 'array:key_1,key_2', 'between:1,2'],
            ],
            $results['rules'],
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_rule_parser_test(): Awaitable<void> {
    await (new ValidationRuleParserTest())->run();
}
