namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{RuleSet, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationPrimaryAttributeTest.php.
 *
 * Upstream reads the protected getPrimaryAttribute() through an anonymous
 * subclass; the Hack Validator is final, so the cases observe it through
 * getDisplayableAttribute(): an attribute whose primary attribute is a
 * wildcard pattern displays as written ("items.0.e_mail"), and any other
 * attribute is snake-cased with spaces ("items.0.e mail"). The fields are
 * named e_mail and na_me so the two displays differ.
 *
 * Left out:
 * - test_it_preserves_the_first_matching_wildcard: which of two matching
 *   patterns is primary is not observable without getPrimaryAttribute();
 *   custom attribute names match the attribute itself first.
 * - test_it_preserves_strict_matching_for_numeric_attributes: attributes
 *   are strings here, so there is no integer 0 to tell apart from "0".
 */
final class ValidationPrimaryAttributeTest extends TestCase {
    public function test_it_refreshes_primary_attributes_when_rules_are_added(
    ): void {
        $validator = self::validator(
            dict['items' => vec[dict['e_mail' => 'a']]],
            dict[],
        );
        self::assertSame(
            'items.0.e mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );

        $validator->addRules(dict['items.*.e_mail' => 'string']);
        self::assertSame(
            'items.0.e_mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );
    }

    public function test_it_refreshes_primary_attributes_when_rules_are_replaced_or_appended(
    ): void {
        $validator = self::validator(
            dict['items' => vec[dict['e_mail' => 'a', 'na_me' => 'b']]],
            dict[],
        );
        self::assertSame(
            'items.0.e mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );

        $validator->setRules(dict['items.*.e_mail' => 'string']);
        self::assertSame(
            'items.0.e_mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );
        self::assertSame(
            'items.0.na me',
            $validator->getDisplayableAttribute('items.0.na_me'),
        );

        $validator->appendRules(dict['items.*.na_me' => 'string']);
        self::assertSame(
            'items.0.na_me',
            $validator->getDisplayableAttribute('items.0.na_me'),
        );
    }

    public function test_it_refreshes_primary_attributes_when_data_changes(
    ): void {
        $validator = self::validator(
            dict['items' => vec[dict['e_mail' => 'a']]],
            dict['items.*.e_mail' => 'string'],
        );
        self::assertSame(
            'items.1.e mail',
            $validator->getDisplayableAttribute('items.1.e_mail'),
        );

        $validator->setData(dict[
            'items' => vec[dict['e_mail' => 'a'], dict['e_mail' => 'b']],
        ]);
        self::assertSame(
            'items.1.e_mail',
            $validator->getDisplayableAttribute('items.1.e_mail'),
        );
    }

    // The pattern sometimes() registers makes it primary even though the
    // callback adds no rules.
    public function test_sometimes_preserves_its_wildcard_precedence_even_when_no_rules_are_added(
    ): void {
        $validator = self::validator(
            dict['items' => vec[dict['e_mail' => 'a']]],
            dict[],
        );
        self::assertSame(
            'items.0.e mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );

        $validator->sometimes('items.0.*', 'required', $_ ==> false);
        self::assertSame(
            'items.0.e_mail',
            $validator->getDisplayableAttribute('items.0.e_mail'),
        );
        self::assertTrue($validator->passes());
    }

    public function test_cross_field_rules_still_resolve_nested_wildcards(
    ): void {
        $validator = self::validator(
            dict[
                'groups' => vec[
                    dict[
                        'items' =>
                            vec[dict['email' => 'a', 'confirmation' => 'a']],
                    ],
                    dict[
                        'items' => vec[
                            dict['email' => 'b', 'confirmation' => 'wrong'],
                        ],
                    ],
                ],
            ],
            dict[
                'groups.*.items.*.confirmation' =>
                    'same:groups.*.items.*.email',
            ],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'groups.1.items.0.confirmation' => dict[
                    'Same' => vec['groups.1.items.0.email'],
                ],
            ],
            $validator->failed(),
        );
    }

    private static function validator(
        dict<arraykey, mixed> $data,
        dict<string, RuleSet> $rules,
    ): Validator {
        return new Validator(
            new Translator(new ArrayLoader(), 'en'),
            $data,
            $rules,
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_validation_primary_attribute_test(
): Awaitable<void> {
    await (new ValidationPrimaryAttributeTest())->run();
}
