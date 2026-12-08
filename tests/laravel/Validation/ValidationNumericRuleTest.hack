namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\Numeric;

/**
 * Port of laravel/framework tests/Validation/ValidationNumericRuleTest.php.
 *
 * Named arguments (strict: true) are passed positionally; when()/unless()
 * callbacks take the rule and the condition value.
 */
final class ValidationNumericRuleTest extends TestCase {
    public function testDefaultNumericRule(): void {
        $rule = Rule::numeric();
        self::assertSame('numeric', $rule->__toString());

        $rule = new Numeric();
        self::assertSame('numeric', $rule->__toString());
    }

    public function testStrictRule(): void {
        $rule = Rule::numeric(true);
        self::assertSame('numeric:strict', $rule->__toString());

        $rule = new Numeric(true);
        self::assertSame('numeric:strict', $rule->__toString());
    }

    public function testBetweenRule(): void {
        $rule = Rule::numeric()->between(1, 10);
        self::assertSame('numeric|between:1,10', $rule->__toString());

        $rule = Rule::numeric()->between(1.5, 10.5);
        self::assertSame('numeric|between:1.5,10.5', $rule->__toString());
    }

    public function testDecimalRule(): void {
        $rule = Rule::numeric()->decimal(2, 4);
        self::assertSame('numeric|decimal:2,4', $rule->__toString());

        $rule = Rule::numeric()->decimal(2);
        self::assertSame('numeric|decimal:2', $rule->__toString());
    }

    public function testDifferentRule(): void {
        $rule = Rule::numeric()->different('some_field');
        self::assertSame('numeric|different:some_field', $rule->__toString());
    }

    public function testDigitsRule(): void {
        $rule = Rule::numeric()->digits(10);
        self::assertSame('numeric|integer|digits:10', $rule->__toString());
    }

    public function testDigitsBetweenRule(): void {
        $rule = Rule::numeric()->digitsBetween(2, 10);
        self::assertSame(
            'numeric|integer|digits_between:2,10',
            $rule->__toString(),
        );
    }

    public function testGreaterThanRule(): void {
        $rule = Rule::numeric()->greaterThan('some_field');
        self::assertSame('numeric|gt:some_field', $rule->__toString());
    }

    public function testGreaterThanOrEqualRule(): void {
        $rule = Rule::numeric()->greaterThanOrEqualTo('some_field');
        self::assertSame('numeric|gte:some_field', $rule->__toString());
    }

    public function testIntegerRule(): void {
        $rule = Rule::numeric()->integer();
        self::assertSame('numeric|integer', $rule->__toString());

        $rule = Rule::numeric()->integer(true);
        self::assertSame('numeric|integer:strict', $rule->__toString());
    }

    public function testLessThanRule(): void {
        $rule = Rule::numeric()->lessThan('some_field');
        self::assertSame('numeric|lt:some_field', $rule->__toString());
    }

    public function testLessThanOrEqualRule(): void {
        $rule = Rule::numeric()->lessThanOrEqualTo('some_field');
        self::assertSame('numeric|lte:some_field', $rule->__toString());
    }

    public function testMaxRule(): void {
        $rule = Rule::numeric()->max(10);
        self::assertSame('numeric|max:10', $rule->__toString());

        $rule = Rule::numeric()->max(10.5);
        self::assertSame('numeric|max:10.5', $rule->__toString());
    }

    public function testMaxDigitsRule(): void {
        $rule = Rule::numeric()->maxDigits(10);
        self::assertSame('numeric|max_digits:10', $rule->__toString());
    }

    public function testMinRule(): void {
        $rule = Rule::numeric()->min(10);
        self::assertSame('numeric|min:10', $rule->__toString());

        $rule = Rule::numeric()->min(10.5);
        self::assertSame('numeric|min:10.5', $rule->__toString());
    }

    public function testMinDigitsRule(): void {
        $rule = Rule::numeric()->minDigits(10);
        self::assertSame('numeric|min_digits:10', $rule->__toString());
    }

    public function testMultipleOfRule(): void {
        $rule = Rule::numeric()->multipleOf(10);
        self::assertSame('numeric|multiple_of:10', $rule->__toString());
    }

    public function testSameRule(): void {
        $rule = Rule::numeric()->same('some_field');
        self::assertSame('numeric|same:some_field', $rule->__toString());
    }

    public function testSizeRule(): void {
        $rule = Rule::numeric()->exactly(10);
        self::assertSame('numeric|integer|size:10', $rule->__toString());
    }

    public function testChainedRules(): void {
        $rule = Rule::numeric()
            ->integer()
            ->multipleOf(10)
            ->lessThanOrEqualTo('some_field')
            ->max(100);
        self::assertSame(
            'numeric|integer|multiple_of:10|lte:some_field|max:100',
            $rule->__toString(),
        );

        $rule = Rule::numeric()
            ->decimal(2)
            ->when(true, ($rule, $_) ==> $rule->same('some_field'))
            ->unless(true, ($rule, $_) ==> $rule->different('some_field_2'));
        self::assertSame(
            'numeric|decimal:2|same:some_field',
            $rule->__toString(),
        );
    }

    public function testNumericValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $rule = Rule::numeric();

        $validator = new Validator(
            $trans,
            dict['numeric' => 'NaN'],
            dict['numeric' => $rule],
        );

        self::assertSame(
            $trans->get('validation.numeric'),
            $validator->errors()->first('numeric'),
        );

        $validator = new Validator(
            $trans,
            dict['numeric' => '100'],
            dict['numeric' => $rule],
        );

        self::assertEmpty($validator->errors()->first('numeric'));

        // Each upstream case validates the rule's string form.
        $cases = vec[
            tuple(Rule::numeric()->between(10, 100), dict['numeric' => '50']),
            tuple(
                Rule::numeric()->different('some_field'),
                dict['numeric' => '50', 'some_field' => '100'],
            ),
            tuple(Rule::numeric()->digits(2), dict['numeric' => '10']),
            tuple(
                Rule::numeric()->digitsBetween(2, 4),
                dict['numeric' => '100'],
            ),
            tuple(
                Rule::numeric()->greaterThan('some_field'),
                dict['numeric' => '100', 'some_field' => '10'],
            ),
            tuple(
                Rule::numeric()->greaterThanOrEqualTo('some_field'),
                dict['numeric' => '100', 'some_field' => '100'],
            ),
            tuple(Rule::numeric()->integer(), dict['numeric' => '10']),
            tuple(
                Rule::numeric()->lessThan('some_field'),
                dict['numeric' => '100', 'some_field' => '150'],
            ),
            tuple(
                Rule::numeric()->lessThanOrEqualTo('some_field'),
                dict['numeric' => '100', 'some_field' => '100'],
            ),
            tuple(Rule::numeric()->max(200), dict['numeric' => '200']),
            tuple(Rule::numeric()->maxDigits(3), dict['numeric' => '100']),
            tuple(Rule::numeric()->min(2), dict['numeric' => '10']),
            tuple(Rule::numeric()->minDigits(2), dict['numeric' => '10']),
            tuple(Rule::numeric()->multipleOf(10), dict['numeric' => '100']),
            tuple(
                Rule::numeric()->same('some_field'),
                dict['numeric' => '100', 'some_field' => '100'],
            ),
            tuple(Rule::numeric()->exactly(10), dict['numeric' => '10']),
        ];

        foreach ($cases as list($rule, $data)) {
            $validator = new Validator(
                $trans,
                $data,
                dict['numeric' => $rule->__toString()],
            );

            self::assertEmpty($validator->errors()->first('numeric'));
        }

        $rule = Rule::numeric()->exactly(10);

        $validator = new Validator(
            $trans,
            dict['numeric' => 10],
            dict['numeric' => vec[$rule]],
        );

        self::assertEmpty($validator->errors()->first('numeric'));
    }

    public function testUniquenessValidation(): void {
        $rule = Rule::numeric()->integer()->digits(2)->exactly(2);
        self::assertSame(
            'numeric|integer|digits:2|size:2',
            $rule->__toString(),
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_numeric_rule_test(): Awaitable<void> {
    await (new ValidationNumericRuleTest())->run();
}
