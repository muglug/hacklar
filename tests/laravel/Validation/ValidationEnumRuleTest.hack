namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\{Enum, EnumCases};

/**
 * Port of laravel/framework tests/Validation/ValidationEnumRuleTest.php.
 *
 * Hack enum cases are their backing values, so passing an enum case and
 * passing its value are the same test. Hack has no unbacked (pure) enums:
 * testValidationPassesWhenPassingInstanceOfPureEnum and
 * testValidationFailsOnPureEnum are left out, and
 * testValidationPassesForAllCasesUntilEitherOnlyOrExceptIsPassed and
 * testOnlyHasHigherOrderThanExcept use the string-backed enum in place of
 * PureEnum. The data provider's Eloquent ArrayObject row is left out
 * (Eloquent's ArrayObject cast is not ported).
 */
final class ValidationEnumRuleTest extends TestCase {
    public function testValidationPassesWhenPassingCorrectEnum(): void {
        $v = new Validator(
            self::translator(),
            dict[
                'status' => 'pending',
                'int_status' => 1,
            ],
            dict[
                'status' => new Enum(ValidationStringStatus::class),
                'int_status' => new Enum(ValidationIntegerStatus::class),
            ],
        );

        self::assertFalse($v->fails());
    }

    public function testValidationPassesWhenPassingInstanceOfEnum(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => ValidationStringStatus::done],
            dict['status' => Rule::enum(ValidationStringStatus::class)],
        );

        self::assertFalse($v->fails());
    }

    public function testValidationFailsWhenProvidingNoExistingCases(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => 'finished'],
            dict['status' => new Enum(ValidationStringStatus::class)],
        );

        self::assertTrue($v->fails());
        self::assertEquals(
            vec['The selected status is invalid.'],
            $v->messages()->get('status'),
        );
    }

    public function testValidationPassesForAllCasesUntilEitherOnlyOrExceptIsPassed(
    ): void {
        $v = new Validator(
            self::translator(),
            dict[
                'status_1' => ValidationStringStatus::pending,
                'status_2' => ValidationStringStatus::done,
                'status_3' => ValidationIntegerStatus::done,
            ],
            dict[
                'status_1' => new Enum(ValidationStringStatus::class),
                'status_2' => (new Enum(ValidationStringStatus::class))
                    ->only(vec[])
                    ->except(vec[]),
                'status_3' => new Enum(ValidationIntegerStatus::class),
            ],
        );

        self::assertTrue($v->passes());
    }

    <<DataProvider('conditionalCasesDataProvider')>>
    public function testValidationPassesWhenOnlyCasesProvided(
        ValidationIntegerStatus $enum,
        EnumCases<ValidationIntegerStatus> $only,
        bool $expected,
    ): void {
        $v = new Validator(
            self::translator(),
            dict['status' => $enum],
            dict[
                'status' => (new Enum(ValidationIntegerStatus::class))
                    ->only($only),
            ],
        );

        self::assertSame($expected, $v->passes());
    }

    <<DataProvider('conditionalCasesDataProvider')>>
    public function testValidationPassesWhenExceptCasesProvided(
        ValidationIntegerStatus $enum,
        EnumCases<ValidationIntegerStatus> $except,
        bool $expected,
    ): void {
        $v = new Validator(
            self::translator(),
            dict['status' => $enum],
            dict[
                'status' => (new Enum(ValidationIntegerStatus::class))
                    ->except($except),
            ],
        );

        self::assertSame($expected, $v->fails());
    }

    public function testOnlyHasHigherOrderThanExcept(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => ValidationStringStatus::pending],
            dict[
                'status' => (new Enum(ValidationStringStatus::class))
                    ->only(ValidationStringStatus::pending)
                    ->except(ValidationStringStatus::pending),
            ],
        );

        self::assertTrue($v->passes());
    }

    public function testValidationFailsWhenProvidingDifferentType(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => 10],
            dict['status' => new Enum(ValidationStringStatus::class)],
        );

        self::assertTrue($v->fails());
        self::assertEquals(
            vec['The selected status is invalid.'],
            $v->messages()->get('status'),
        );
    }

    public function testValidationPassesWhenProvidingDifferentTypeThatIsCastableToTheEnumType(
    ): void {
        $v = new Validator(
            self::translator(),
            dict['status' => '1'],
            dict['status' => new Enum(ValidationIntegerStatus::class)],
        );

        self::assertFalse($v->fails());
    }

    public function testValidationFailsWhenProvidingNull(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => null],
            dict['status' => new Enum(ValidationStringStatus::class)],
        );

        self::assertTrue($v->fails());
        self::assertEquals(
            vec['The selected status is invalid.'],
            $v->messages()->get('status'),
        );
    }

    public function testValidationPassesWhenProvidingNullButTheFieldIsNullable(
    ): void {
        $v = new Validator(
            self::translator(),
            dict['status' => null],
            dict[
                'status' => vec[
                    'nullable',
                    new Enum(ValidationStringStatus::class),
                ],
            ],
        );

        self::assertFalse($v->fails());
    }

    public function testValidationFailsWhenProvidingStringToIntegerType(
    ): void {
        $v = new Validator(
            self::translator(),
            dict['status' => 'abc'],
            dict['status' => new Enum(ValidationIntegerStatus::class)],
        );

        self::assertTrue($v->fails());
        self::assertEquals(
            vec['The selected status is invalid.'],
            $v->messages()->get('status'),
        );
    }

    public function testValidationFailsWhenUsingDifferentCase(): void {
        $v = new Validator(
            self::translator(),
            dict['status' => 'DONE'],
            dict['status' => new Enum(ValidationStringStatus::class)],
        );

        self::assertTrue($v->fails());
        self::assertEquals(
            vec['The selected status is invalid.'],
            $v->messages()->get('status'),
        );
    }

    public function conditionalCasesDataProvider(): vec<vec<mixed>> {
        return vec[
            vec[
                ValidationIntegerStatus::done,
                ValidationIntegerStatus::done,
                true,
            ],
            vec[
                ValidationIntegerStatus::done,
                vec[
                    ValidationIntegerStatus::done,
                    ValidationIntegerStatus::pending,
                ],
                true,
            ],
            vec[
                ValidationIntegerStatus::done,
                new Collection(
                    vec[
                        ValidationIntegerStatus::done,
                        ValidationIntegerStatus::pending,
                    ],
                ),
                true,
            ],
            vec[
                ValidationIntegerStatus::pending,
                vec[
                    ValidationIntegerStatus::done,
                    ValidationIntegerStatus::pending,
                ],
                true,
            ],
            vec[
                ValidationIntegerStatus::done,
                ValidationIntegerStatus::pending,
                false,
            ],
        ];
    }

    public function testCustomMessageUsingDotNotationAndFqcnWorks(): void {
        $v = new Validator(
            self::translator(),
            dict[
                'status' => 'invalid_value',
                'status_fqcn' => 'another_invalid',
            ],
            dict[
                'status' => new Enum(ValidationStringStatus::class),
                'status_fqcn' => new Enum(ValidationStringStatus::class),
            ],
            dict[
                'status.enum' => 'Please choose a valid status (dot notation)',
                'status_fqcn.Illuminate\Validation\Rules\Enum' =>
                    'Please choose a valid status (fqcn)',
            ],
        );

        self::assertTrue($v->fails());

        self::assertSame(
            vec[
                'Please choose a valid status (dot notation)',
                'Please choose a valid status (fqcn)',
            ],
            $v->messages()->all(),
        );
    }

    public function testEnumRuleIsStringable(): void {
        $rule = new Enum(ValidationStringStatus::class);

        self::assertSame('in:"pending","done"', $rule->__toString());
    }

    public function testEnumRuleStringableWithOnly(): void {
        $rule = (new Enum(ValidationStringStatus::class))
            ->only(vec[ValidationStringStatus::pending]);

        self::assertSame('in:"pending"', $rule->__toString());
    }

    public function testEnumRuleStringableWithExcept(): void {
        $rule = (new Enum(ValidationStringStatus::class))
            ->except(vec[ValidationStringStatus::pending]);

        self::assertSame('in:"done"', $rule->__toString());
    }

    private static function translator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

<<__EntryPoint>>
async function laravel_validation_enum_rule_test(): Awaitable<void> {
    await (new ValidationEnumRuleTest())->run();
}
