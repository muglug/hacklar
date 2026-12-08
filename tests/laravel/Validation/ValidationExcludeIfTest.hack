namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;
use type Illuminate\Validation\Rules\ExcludeIf;

/**
 * Port of laravel/framework tests/Validation/ValidationExcludeIfTest.php.
 *
 * Left out: testItRejectsNonCallableNonBooleanArguments (int, float,
 * string, object and null conditions), as ExcludeIf's RuleCondition type
 * rejects them statically; and testItThrowsExceptionIfRuleIsNotSerializable,
 * which relies on PHP refusing to serialize closures.
 */
final class ValidationExcludeIfTest extends TestCase {
    public function testItReturnsStringVersionOfRuleWhenCast(): void {
        $rule = new ExcludeIf(() ==> true);

        self::assertSame('exclude', $rule->__toString());

        $rule = new ExcludeIf(() ==> false);

        self::assertSame('', $rule->__toString());

        $rule = new ExcludeIf(true);

        self::assertSame('exclude', $rule->__toString());

        $rule = new ExcludeIf(false);

        self::assertSame('', $rule->__toString());
    }

    public function testItAcceptsCallableAndBooleanArguments(): void {
        new ExcludeIf(false);
        new ExcludeIf(true);
        new ExcludeIf(() ==> true);

        self::assertTrue(true);
    }

    public function testExcludeIfRuleValidation(): void {
        $ruleTrue = new ExcludeIf(true);

        $ruleFalse = new ExcludeIf(false);

        $trans = new Translator(new ArrayLoader(), 'en');

        $data = dict['foo' => 'FOO', 'bar' => 'BAR'];

        $v = new Validator(
            $trans,
            $data,
            dict['foo' => $ruleTrue, 'bar' => 'nullable'],
        );
        self::assertTrue($v->passes());
        self::assertSame(dict['bar' => 'BAR'], $v->validated());

        $v = new Validator(
            $trans,
            $data,
            dict['foo' => $ruleTrue->__toString(), 'bar' => 'nullable'],
        );
        self::assertTrue($v->passes());
        self::assertSame(dict['bar' => 'BAR'], $v->validated());

        $v = new Validator(
            $trans,
            $data,
            dict['foo' => vec[$ruleTrue], 'bar' => 'nullable'],
        );
        self::assertTrue($v->passes());
        self::assertSame(dict['bar' => 'BAR'], $v->validated());

        $v = new Validator(
            $trans,
            $data,
            dict['foo' => $ruleFalse, 'bar' => 'nullable'],
        );
        self::assertTrue($v->passes());
        self::assertSame($data, $v->validated());
    }
}

<<__EntryPoint>>
async function laravel_validation_exclude_if_test(): Awaitable<void> {
    await (new ValidationExcludeIfTest())->run();
}
