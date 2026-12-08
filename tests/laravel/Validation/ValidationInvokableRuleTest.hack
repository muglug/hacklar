namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\HasImplicitFlag;
use type Illuminate\Contracts\Validation\{
    DataAwareRule,
    ValidationFailCallback,
    ValidationRule,
    ValidatorAwareRule,
};
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{InvokableValidationRule, Validator};

final class ValidationInvokableRuleTestPassingRule implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $_fail,
    ): void {
        //
    }
}

final class ValidationInvokableRuleTestFailingRule implements ValidationRule {
    public function validate(
        string $attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        $fail(
            "The {$attribute} attribute is not 'foo'. Got '".
            (string)($value as string).
            "' instead.",
        );
    }
}

final class ValidationInvokableRuleTestMultipleErrorsRule
    implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('Error message 1.');
        $fail('Error message 2.');
    }
}

final class ValidationInvokableRuleTestTranslatingRule
    implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('validation.translated-error')->translate();
    }
}

final class ValidationInvokableRuleTestReplacingRule implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        if ($value !== null) {
            $fail('validation.translated-error')->translate(dict[
                'baz' => 'xxxx',
            ]);
        }
    }
}

final class ValidationInvokableRuleTestNonNullTranslatingRule
    implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $value,
        ValidationFailCallback $fail,
    ): void {
        if ($value !== null) {
            $fail('validation.translated-error')->translate();
        }
    }
}

final class ValidationInvokableRuleTestLocaleRule implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('validation.translated-error')->translate(dict[], 'en');
        $fail('validation.translated-error')->translate(dict[], 'fr');
    }
}

final class ValidationInvokableRuleTestDataAwareRule
    implements ValidationRule, DataAwareRule {
    public dict<arraykey, mixed> $data = dict[];

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent contract. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;

        return $this;
    }

    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        if ($this->data === dict[]) {
            $fail('xxxx');
        }
    }
}

final class ValidationInvokableRuleTestValidatorAwareRule
    implements ValidationRule, ValidatorAwareRule {
    public ?Validator $validator = null;

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent contract. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;

        return $this;
    }

    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        if ($this->validator === null) {
            $fail('xxxx');
        }
    }
}

// Laravel's anonymous rule with a public $implicit property.
final class ValidationInvokableRuleTestFlaggedRule
    implements ValidationRule, HasImplicitFlag {
    public function __construct(private bool $implicit) {}

    public function implicit(): bool {
        return $this->implicit;
    }

    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('xxxx');
    }
}

final class ValidationInvokableRuleTestErrorKeyRule implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('bar.baz', 'Another attribute error.');
        $fail('This attribute error.');
    }
}

final class ValidationInvokableRuleTestChoiceRule implements ValidationRule {
    public function validate(
        string $_attribute,
        mixed $_value,
        ValidationFailCallback $fail,
    ): void {
        $fail('validation.translated-error')->translateChoice(2);
    }
}

/**
 * Port of laravel/framework tests/Validation/ValidationInvokableRuleTest.php.
 *
 * The anonymous rule classes are named classes. Laravel's public $implicit
 * property becomes HackCompat\Validation\HasImplicitFlag::implicit().
 */
final class ValidationInvokableRuleTest extends TestCase {
    public function testItCanPass(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestPassingRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->passes());
        self::assertSame(dict[], $validator->messages()->messages());
    }

    public function testItCanFail(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestFailingRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    "The foo attribute is not 'foo'. Got 'bar' instead.",
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanReturnMultipleErrorMessages(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestMultipleErrorsRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    'Error message 1.',
                    'Error message 2.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanTranslateMessages(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.translated-error' => 'Translated error message.'],
            'en',
        );
        $rule = new ValidationInvokableRuleTestTranslatingRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    'Translated error message.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItPerformsReplacementsWhenTranslating(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.translated-error' =>
                    'attribute: :attribute input: :input position: :position index: :index baz: :baz',
            ],
            'en',
        );
        $rule = new ValidationInvokableRuleTestReplacingRule();

        $validator = new Validator(
            $trans,
            dict['foo' => vec[null, 'bar']],
            dict['foo.*' => $rule],
        );

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo.1' => vec[
                    'attribute: foo.1 input: bar position: 2 index: 1 baz: xxxx',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItLooksForLanguageFileCustomisations(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.translated-error' => 'attribute: :attribute'],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes.foo' => 'email address'],
            'en',
        );
        $rule = new ValidationInvokableRuleTestNonNullTranslatingRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    'attribute: email address',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanSpecifyLocaleWhenTranslating(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.translated-error' => 'English'],
            'en',
        );
        $trans->addLines(dict['validation.translated-error' => 'French'], 'fr');
        $rule = new ValidationInvokableRuleTestLocaleRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    'English',
                    'French',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanAccessDataDuringValidation(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestDataAwareRule();

        $validator = new Validator(
            $trans,
            dict['foo' => 'bar', 'bar' => 'baz'],
            dict['foo' => $rule],
        );

        self::assertTrue($validator->passes());
        self::assertSame(
            dict[
                'foo' => 'bar',
                'bar' => 'baz',
            ],
            $rule->data,
        );
    }

    public function testItCanAccessValidatorDuringValidation(): void {
        $trans = self::getIlluminateArrayTranslator();

        $rule = new ValidationInvokableRuleTestValidatorAwareRule();

        $validator = new Validator(
            $trans,
            dict['foo' => 'bar', 'bar' => 'baz'],
            dict['foo' => $rule],
        );

        self::assertTrue($validator->passes());
        self::assertSame($validator, $rule->validator);
    }

    public function testItCanBeExplicit(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestFlaggedRule(false);

        $validator =
            new Validator($trans, dict['foo' => ''], dict['foo' => $rule]);

        self::assertTrue($validator->passes());
        self::assertSame(dict[], $validator->messages()->messages());
    }

    public function testItCanBeImplicit(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestFlaggedRule(true);

        $validator =
            new Validator($trans, dict['foo' => ''], dict['foo' => $rule]);

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'foo' => vec[
                    'xxxx',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItIsExplicitByDefault(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestMultipleErrorsRule();

        $validator =
            new Validator($trans, dict['foo' => ''], dict['foo' => $rule]);

        self::assertTrue($validator->passes());
        self::assertSame(dict[], $validator->messages()->messages());
    }

    public function testItCanSpecifyTheValidationErrorKeyForTheErrorMessage(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestErrorKeyRule();

        $validator =
            new Validator($trans, dict['foo' => 'xxxx'], dict['foo' => $rule]);

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'bar.baz' => vec[
                    'Another attribute error.',
                ],
                'foo' => vec[
                    'This attribute error.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanTranslateWithChoices(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.translated-error' =>
                    'There is one error.|There are many errors.',
            ],
            'en',
        );
        $rule = new ValidationInvokableRuleTestChoiceRule();

        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);

        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'foo' => vec[
                    'There are many errors.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testExplicitRuleCanUseInlineValidationMessages(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestFlaggedRule(false);

        $validator = new Validator(
            $trans,
            dict['foo' => 'bar'],
            dict['foo' => $rule],
            dict[\get_class($rule) => ':attribute custom.'],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'foo' => vec[
                    'foo custom.',
                ],
            ],
            $validator->messages()->messages(),
        );

        $validator = new Validator(
            $trans,
            dict['foo' => 'bar'],
            dict['foo' => $rule],
            dict['foo.'.\get_class($rule) => ':attribute custom with key.'],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'foo' => vec[
                    'foo custom with key.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testImplicitRuleCanUseInlineValidationMessages(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rule = new ValidationInvokableRuleTestFlaggedRule(true);

        $validator = new Validator(
            $trans,
            dict['foo' => ''],
            dict['foo' => $rule],
            dict[\get_class($rule) => ':attribute custom.'],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'foo' => vec[
                    'foo custom.',
                ],
            ],
            $validator->messages()->messages(),
        );

        $validator = new Validator(
            $trans,
            dict['foo' => ''],
            dict['foo' => $rule],
            dict['foo.'.\get_class($rule) => ':attribute custom with key.'],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            dict[
                'foo' => vec[
                    'foo custom with key.',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanReturnInvokableRule(): void {
        $rule = new ValidationInvokableRuleTestMultipleErrorsRule();

        $invokableValidationRule = InvokableValidationRule::make($rule);

        self::assertSame($rule, $invokableValidationRule->invokable());
    }

    private static function getIlluminateArrayTranslator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

<<__EntryPoint>>
async function laravel_validation_invokable_rule_test(): Awaitable<void> {
    await (new ValidationInvokableRuleTest())->run();
}
