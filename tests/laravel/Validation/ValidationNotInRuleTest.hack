namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\NotIn;

/**
 * Port of laravel/framework tests/Validation/ValidationNotInRuleTest.php.
 *
 * Hack enum values are their backing values, so the enum cases pass the
 * enum constants directly. The provider rows that pass a rule object
 * instead of a string run as testNotInRuleRejectsNumericallyEqualValuesUsingRuleObject.
 * Left out: the PureEnum case, as Hack has no unbacked enums.
 */
final class ValidationNotInRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = new NotIn(vec['Laravel', 'Framework', 'PHP']);

        self::assertSame(
            'not_in:"Laravel","Framework","PHP"',
            $rule->__toString(),
        );

        $rule = new NotIn(new Collection(vec['Taylor', 'Michael', 'Tim']));

        self::assertSame(
            'not_in:"Taylor","Michael","Tim"',
            $rule->__toString(),
        );

        $rule = Rule::notIn(new Collection(vec[1, 2, 3, 4]));

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::notIn(vec[1, 2, 3, 4]);

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::notIn(new ValidationValues());

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = new NotIn(new ValidationValues());

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::notIn('1', '2', '3', '4');

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = new NotIn('1', '2', '3', '4');

        self::assertSame('not_in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::notIn(vec[ValidationStringStatus::done]);

        self::assertSame('not_in:"done"', $rule->__toString());

        $rule = Rule::notIn(vec[ValidationIntegerStatus::done]);

        self::assertSame('not_in:"2"', $rule->__toString());
    }

    public function testNotInRuleValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => Rule::notIn('bar', 'baz')],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => Rule::notIn('bar', 'baz')->__toString()],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec[Rule::notIn('foo', 'bar')]],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['required', Rule::notIn('bar', 'baz')]],
        );
        self::assertTrue($v->passes());
    }

    <<DataProvider('numericallyEqualValuesProvider')>>
    public function testNotInRuleRejectsNumericallyEqualValues(
        string $rule,
        mixed $value,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator($trans, dict['x' => $value], dict['x' => $rule]);

        self::assertFalse($v->passes());
    }

    public function testNotInRuleRejectsNumericallyEqualValuesUsingRuleObject(
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => '+2'],
            dict['x' => vec[Rule::notIn(vec[1, 2])]],
        );

        self::assertFalse($v->passes());
    }

    public function numericallyEqualValuesProvider(): vec<vec<mixed>> {
        return vec[
            vec['not_in:1', '1'],
            vec['not_in:1', 1],
            vec['not_in:1', 1.0],
            vec['not_in:1', true],
            vec['not_in:1', '+1'],
            vec['not_in:1', '01'],
            vec['not_in:1', '1.0'],
            vec['not_in:1', '1e0'],
            vec['not_in:1', ' 1'],
            vec['not_in:1', "1\n"],
            vec['integer|not_in:1', '+1'],
            vec['numeric|not_in:1', '01'],
            vec['numeric|not_in:1', '1.0'],
            vec['integer|not_in:0', '-0'],
            vec['numeric|not_in:1.5', '1.50'],
        ];
    }

    <<DataProvider('differentValuesProvider')>>
    public function testNotInRuleAcceptsValuesThatAreNotListed(
        string $rule,
        mixed $value,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator($trans, dict['x' => $value], dict['x' => $rule]);

        self::assertTrue($v->passes());
    }

    public function differentValuesProvider(): vec<vec<mixed>> {
        return vec[
            vec['not_in:1', '2'],
            vec['not_in:1', '11'],
            vec['not_in:1', '1a'],
            vec['not_in:1', '0x1'],
            vec['not_in:1', '1.01'],
            vec['not_in:1', ''],
            vec['not_in:abc', 'ABC'],
            vec['not_in:0', 'abc'],
            vec['not_in:0', ''],
            vec['not_in:0e1', '0e2-'],
            vec['integer|not_in:9007199254740992', '9007199254740993'],
        ];
    }

    public function testNotInRuleRejectsArraysContainingAListedValue(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => vec['user', 'admin']],
            dict['x' => 'array|not_in:admin'],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec['admin']],
            dict['x' => 'array|not_in:admin'],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec['admin']],
            dict['x' => 'not_in:admin'],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec['2', '+1']],
            dict['x' => 'array|not_in:1'],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec['user', 'guest']],
            dict['x' => 'array|not_in:admin'],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec[]],
            dict['x' => 'array|not_in:admin'],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => vec[vec['admin']]],
            dict['x' => 'array|not_in:admin'],
        );
        self::assertTrue($v->passes());
    }

    public function testInRuleRemainsStrict(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator($trans, dict['x' => '+1'], dict['x' => 'in:1']);
        self::assertFalse($v->passes());

        $v = new Validator($trans, dict['x' => '1'], dict['x' => 'in:1']);
        self::assertTrue($v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_not_in_rule_test(): Awaitable<void> {
    await (new ValidationNotInRuleTest())->run();
}
