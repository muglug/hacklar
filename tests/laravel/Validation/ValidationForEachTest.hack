namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\Dict;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationForEachTest.php.
 *
 * Rule::forEach() callbacks take the four parameters of
 * NestedRulesCallback.  Laravel's assertEquals() ignores
 * the order of message keys, so both sides are sorted by key here.
 */
final class ValidationForEachTest extends TestCase {
    public function testForEachCallbacksCanProperlySegmentRules(): void {
        $data = dict[
            'items' => vec[
                // Contains duplicate ID.
                dict[
                    'discounts' =>
                        vec[dict['id' => 1], dict['id' => 1], dict['id' => 2]],
                ],
                dict['discounts' => vec[dict['id' => 1], dict['id' => 2]]],
            ],
        ];

        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict['discounts.*.id' => 'distinct'],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.discounts.0.id' => vec['validation.distinct'],
                'items.0.discounts.1.id' => vec['validation.distinct'],
            ],
            $v,
        );
    }

    public function testForEachCallbacksCanBeRecursivelyNested(): void {
        $data = dict[
            'items' => vec[
                // Contains duplicate ID.
                dict[
                    'discounts' =>
                        vec[dict['id' => 1], dict['id' => 1], dict['id' => 2]],
                ],
                dict['discounts' => vec[dict['id' => 1], dict['id' => 2]]],
            ],
        ];

        $inner = Rule::forEach(($_, $_, $_, $_) ==> 'distinct');
        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict['discounts.*.id' => $inner],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.discounts.0.id' => vec['validation.distinct'],
                'items.0.discounts.1.id' => vec['validation.distinct'],
            ],
            $v,
        );
    }

    public function testForEachCallbacksCanReturnMultipleValidationRules(
    ): void {
        $data = dict[
            'items' => vec[
                dict[
                    'discounts' => vec[
                        dict['id' => 1, 'percent' => 30, 'discount' => 1400],
                        dict['id' => 1, 'percent' => -1, 'discount' => 12300],
                        dict['id' => 2, 'percent' => 120, 'discount' => 1200],
                    ],
                ],
                dict[
                    'discounts' => vec[
                        dict[
                            'id' => 1,
                            'percent' => 30,
                            'discount' => 'invalid',
                        ],
                        dict[
                            'id' => 2,
                            'percent' => 'invalid',
                            'discount' => 1250,
                        ],
                        dict[
                            'id' => 3,
                            'percent' => 'invalid',
                            'discount' => 'invalid',
                        ],
                    ],
                ],
            ],
        ];
        $inner = Rule::forEach(
            ($_, $_, $_, $_) ==> dict[
                'id' => 'distinct',
                'percent' => 'numeric|min:0|max:100',
                'discount' => 'numeric',
            ],
        );
        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict[
                    'discounts.*.id' => 'distinct',
                    'discounts.*' => $inner,
                ],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.discounts.0.id' => vec['validation.distinct'],
                'items.0.discounts.1.id' => vec['validation.distinct'],
                'items.0.discounts.1.percent' => vec['validation.min.numeric'],
                'items.0.discounts.2.percent' => vec['validation.max.numeric'],
                'items.1.discounts.0.discount' => vec['validation.numeric'],
                'items.1.discounts.1.percent' => vec['validation.numeric'],
                'items.1.discounts.2.percent' => vec['validation.numeric'],
                'items.1.discounts.2.discount' => vec['validation.numeric'],
            ],
            $v,
        );
    }

    public function testForEachCallbacksCanReturnArraysOfValidationRules(
    ): void {
        $data = dict[
            'items' => vec[
                // Contains duplicate ID.
                dict[
                    'discounts' =>
                        vec[dict['id' => 1], dict['id' => 1], dict['id' => 2]],
                ],
                dict[
                    'discounts' =>
                        vec[dict['id' => 1], dict['id' => 'invalid']],
                ],
            ],
        ];

        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==>
                    dict['discounts.*.id' => vec['distinct', 'numeric']],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.discounts.0.id' => vec['validation.distinct'],
                'items.0.discounts.1.id' => vec['validation.distinct'],
                'items.1.discounts.1.id' => vec['validation.numeric'],
            ],
            $v,
        );
    }

    public function testForEachCallbacksCanReturnDifferentRules(): void {
        $data = dict[
            'items' => vec[
                dict[
                    'discounts' => vec[
                        dict['id' => 1, 'type' => 'percent', 'discount' => 120],
                        dict[
                            'id' => 1,
                            'type' => 'absolute',
                            'discount' => 100,
                        ],
                        dict['id' => 2, 'type' => 'percent', 'discount' => 50],
                    ],
                ],
                dict[
                    'discounts' => vec[
                        dict[
                            'id' => 2,
                            'type' => 'percent',
                            'discount' => 'invalid',
                        ],
                        dict[
                            'id' => 3,
                            'type' => 'absolute',
                            'discount' => 2000,
                        ],
                    ],
                ],
            ],
        ];

        $inner = Rule::forEach(
            ($value, $_, $_, $_) ==> $value is KeyedContainer<_, _> &&
                ($value['type'] ?? null) === 'percent'
                ? dict['discount' => 'numeric|min:0|max:100']
                : dict['discount' => 'numeric'],
        );
        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict[
                    'discounts.*.id' => 'distinct',
                    'discounts.*.type' => 'in:percent,absolute',
                    'discounts.*' => $inner,
                ],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.discounts.0.id' => vec['validation.distinct'],
                'items.0.discounts.1.id' => vec['validation.distinct'],
                'items.0.discounts.0.discount' => vec['validation.max.numeric'],
                'items.1.discounts.0.discount' => vec['validation.numeric'],
            ],
            $v,
        );
    }

    public function testForEachCallbacksDoNotBreakRegexRules(): void {
        $data = dict[
            'items' => vec[
                dict[
                    'users' =>
                        vec[dict['type' => 'super'], dict['type' => 'invalid']],
                ],
            ],
        ];

        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==>
                    dict['users.*.type' => 'regex:/^(super)$/i'],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict['items.0.users.1.type' => vec['validation.regex']],
            $v,
        );
    }

    public function testForEachCallbacksCanContainMultipleRegexRules(): void {
        $data = dict[
            'items' => vec[
                dict[
                    'users' =>
                        vec[dict['type' => 'super'], dict['type' => 'invalid']],
                ],
            ],
        ];

        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict[
                    'users.*.type' => vec[
                        'regex:/^(super)$/i',
                        'notregex:/^(invalid)$/i',
                    ],
                ],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);

        self::assertFalse($v->passes());

        self::assertMessages(
            dict[
                'items.0.users.1.type' => vec[
                    'validation.regex',
                    'validation.notregex',
                ],
            ],
            $v,
        );
    }

    public function testConditionalRulesCanBeAddedToForEachWithAssociativeArray(
    ): void {
        $v = new Validator(
            $this->getIlluminateArrayTranslator(),
            dict['foo' => vec[dict['bar' => true], dict['bar' => false]]],
            dict[
                'foo.*' => Rule::forEach(
                    ($_, $_, $_, $_) ==> dict[
                        'bar' =>
                            Rule::when(true, vec['accepted'], vec['declined']),
                    ],
                ),
            ],
        );

        self::assertMessages(
            dict['foo.1.bar' => vec['validation.accepted']],
            $v,
        );
    }

    public function testConditionalRulesCanBeAddedToForEachWithList(): void {
        $v = new Validator(
            $this->getIlluminateArrayTranslator(),
            dict['foo' => vec[dict['bar' => true], dict['bar' => false]]],
            dict[
                'foo.*.bar' => Rule::forEach(
                    ($_, $_, $_, $_) ==> vec[
                        Rule::when(true, vec['accepted'], vec['declined']),
                    ],
                ),
            ],
        );

        self::assertMessages(
            dict['foo.1.bar' => vec['validation.accepted']],
            $v,
        );
    }

    public function testConditionalRulesCanBeAddedToForEachWithObject(): void {
        $v = new Validator(
            $this->getIlluminateArrayTranslator(),
            dict['foo' => vec[dict['bar' => true], dict['bar' => false]]],
            dict[
                'foo.*.bar' => Rule::forEach(
                    ($_, $_, $_, $_) ==>
                        Rule::when(true, vec['accepted'], vec['declined']),
                ),
            ],
        );

        self::assertMessages(
            dict['foo.1.bar' => vec['validation.accepted']],
            $v,
        );
    }

    public function testForEachWithEmptyAndNullValues(): void {
        $data = dict[
            'items' => vec[
                dict['discounts' => null],
                dict['discounts' => vec[]],
                dict['discounts' => vec[null]],
            ],
        ];

        $rules = dict[
            'items.*' => Rule::forEach(
                ($_, $_, $_, $_) ==> dict[
                    'discounts' => 'required|array',
                    'discounts.*' => 'required|array',
                ],
            ),
        ];

        $v =
            new Validator($this->getIlluminateArrayTranslator(), $data, $rules);
        self::assertFalse($v->passes());
        self::assertMessages(
            dict[
                'items.0.discounts' => vec['validation.required'],
                'items.1.discounts' => vec['validation.required'],
                'items.2.discounts.0' => vec['validation.required'],
            ],
            $v,
        );
    }

    public function testForEachRulesAreAppliedToEmptyKeys(): void {
        $v = new Validator(
            $this->getIlluminateArrayTranslator(),
            dict['items' => dict['' => dict['name' => 'Taylor']]],
            dict[
                'items.*' => Rule::forEach(
                    ($_, $_, $_, $_) ==> dict['name' => 'in:Abigail'],
                ),
            ],
        );

        self::assertFalse($v->passes());
        self::assertMessages(dict['items..name' => vec['validation.in']], $v);
    }

    private static function assertMessages(
        dict<string, vec<string>> $expected,
        Validator $v,
    ): void {
        self::assertSame(
            Dict\sort_by_key($expected),
            Dict\sort_by_key($v->getMessageBag()->toArray()),
        );
    }

    public function getIlluminateArrayTranslator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

<<__EntryPoint>>
async function laravel_validation_for_each_test(): Awaitable<void> {
    await (new ValidationForEachTest())->run();
}
