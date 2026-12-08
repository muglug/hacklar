namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\StringRule;

/**
 * Port of laravel/framework tests/Validation/ValidationStringRuleTest.php.
 *
 * Named arguments (ascii: true) are passed positionally; when()/unless()
 * callbacks take the rule and the condition value.
 */
final class ValidationStringRuleTest extends TestCase {
    public function testDefaultStringRule(): void {
        $rule = Rule::string();
        self::assertSame('string', $rule->__toString());

        $rule = new StringRule();
        self::assertSame('string', $rule->__toString());
    }

    public function testMinRule(): void {
        $rule = Rule::string()->min(3);
        self::assertSame('string|min:3', $rule->__toString());
    }

    public function testMaxRule(): void {
        $rule = Rule::string()->max(255);
        self::assertSame('string|max:255', $rule->__toString());
    }

    public function testBetweenRule(): void {
        $rule = Rule::string()->between(3, 255);
        self::assertSame('string|between:3,255', $rule->__toString());
    }

    public function testExactlyRule(): void {
        $rule = Rule::string()->exactly(10);
        self::assertSame('string|size:10', $rule->__toString());
    }

    public function testAlphaRule(): void {
        $rule = Rule::string()->alpha();
        self::assertSame('string|alpha', $rule->__toString());

        $rule = Rule::string()->alpha(true);
        self::assertSame('string|alpha:ascii', $rule->__toString());
    }

    public function testAlphaNumericRule(): void {
        $rule = Rule::string()->alphaNumeric();
        self::assertSame('string|alpha_num', $rule->__toString());

        $rule = Rule::string()->alphaNumeric(true);
        self::assertSame('string|alpha_num:ascii', $rule->__toString());
    }

    public function testAlphaDashRule(): void {
        $rule = Rule::string()->alphaDash();
        self::assertSame('string|alpha_dash', $rule->__toString());

        $rule = Rule::string()->alphaDash(true);
        self::assertSame('string|alpha_dash:ascii', $rule->__toString());
    }

    public function testAsciiRule(): void {
        $rule = Rule::string()->ascii();
        self::assertSame('string|ascii', $rule->__toString());
    }

    public function testUppercaseRule(): void {
        $rule = Rule::string()->uppercase();
        self::assertSame('string|uppercase', $rule->__toString());
    }

    public function testLowercaseRule(): void {
        $rule = Rule::string()->lowercase();
        self::assertSame('string|lowercase', $rule->__toString());
    }

    public function testStartsWithRule(): void {
        $rule = Rule::string()->startsWith('foo');
        self::assertSame('string|starts_with:foo', $rule->__toString());

        $rule = Rule::string()->startsWith('foo', 'bar');
        self::assertSame('string|starts_with:foo,bar', $rule->__toString());
    }

    public function testEndsWithRule(): void {
        $rule = Rule::string()->endsWith('.com');
        self::assertSame('string|ends_with:.com', $rule->__toString());

        $rule = Rule::string()->endsWith('.com', '.org');
        self::assertSame('string|ends_with:.com,.org', $rule->__toString());
    }

    public function testDoesntStartWithRule(): void {
        $rule = Rule::string()->doesntStartWith('foo');
        self::assertSame('string|doesnt_start_with:foo', $rule->__toString());

        $rule = Rule::string()->doesntStartWith('foo', 'bar');
        self::assertSame(
            'string|doesnt_start_with:foo,bar',
            $rule->__toString(),
        );
    }

    public function testDoesntEndWithRule(): void {
        $rule = Rule::string()->doesntEndWith('.exe');
        self::assertSame('string|doesnt_end_with:.exe', $rule->__toString());

        $rule = Rule::string()->doesntEndWith('.exe', '.bat');
        self::assertSame(
            'string|doesnt_end_with:.exe,.bat',
            $rule->__toString(),
        );
    }

    public function testChainedRules(): void {
        $rule = Rule::string()
            ->min(3)
            ->max(255)
            ->alpha()
            ->uppercase();
        self::assertSame(
            'string|min:3|max:255|alpha|uppercase',
            $rule->__toString(),
        );

        $rule = Rule::string()
            ->between(1, 100)
            ->when(true, ($rule, $_) ==> $rule->startsWith('prefix'))
            ->unless(true, ($rule, $_) ==> $rule->endsWith('suffix'));
        self::assertSame(
            'string|between:1,100|starts_with:prefix',
            $rule->__toString(),
        );
    }

    public function testStringValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $rule = Rule::string();

        $validator =
            new Validator($trans, dict['field' => 123], dict['field' => $rule]);

        self::assertSame(
            $trans->get('validation.string'),
            $validator->errors()->first('field'),
        );

        $validator = new Validator(
            $trans,
            dict['field' => 'hello'],
            dict['field' => $rule],
        );

        self::assertEmpty($validator->errors()->first('field'));

        $rule = Rule::string()->min(3)->max(10);

        $validator = new Validator(
            $trans,
            dict['field' => 'hello'],
            dict['field' => $rule],
        );

        self::assertEmpty($validator->errors()->first('field'));

        $rule = Rule::string()->min(3)->max(10);

        $validator = new Validator(
            $trans,
            dict['field' => 'ab'],
            dict['field' => $rule],
        );

        self::assertNotEmpty($validator->errors()->first('field'));

        $rule = Rule::string()->min(3)->max(10);

        $validator = new Validator(
            $trans,
            dict['field' => 'this string is too long'],
            dict['field' => $rule],
        );

        self::assertNotEmpty($validator->errors()->first('field'));

        $rule = Rule::string()->uppercase();

        $validator = new Validator(
            $trans,
            dict['field' => 'HELLO'],
            dict['field' => $rule],
        );

        self::assertEmpty($validator->errors()->first('field'));

        $rule = Rule::string()->uppercase();

        $validator = new Validator(
            $trans,
            dict['field' => 'hello'],
            dict['field' => $rule],
        );

        self::assertNotEmpty($validator->errors()->first('field'));
    }

    public function testUniquenessOfConstraints(): void {
        $rule = Rule::string()->alpha()->alpha();
        self::assertSame('string|alpha', $rule->__toString());
    }
}

<<__EntryPoint>>
async function laravel_validation_string_rule_test(): Awaitable<void> {
    await (new ValidationStringRuleTest())->run();
}
