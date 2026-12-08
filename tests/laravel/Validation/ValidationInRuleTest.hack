namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\In;

/**
 * Port of laravel/framework tests/Validation/ValidationInRuleTest.php.
 *
 * Hack enum values are their backing values, so the enum cases pass the
 * enum constants directly. Left out: the PureEnum case, as Hack has no
 * unbacked enums.
 */
final class ValidationInRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = new In(vec['Laravel', 'Framework', 'PHP']);

        self::assertSame('in:"Laravel","Framework","PHP"', $rule->__toString());

        $rule = new In(new Collection(vec['Taylor', 'Michael', 'Tim']));

        self::assertSame('in:"Taylor","Michael","Tim"', $rule->__toString());

        $rule = new In(
            vec['Life, the Universe and Everything', 'this is a "quote"'],
        );

        self::assertSame(
            'in:"Life, the Universe and Everything","this is a ""quote"""',
            $rule->__toString(),
        );

        $rule = Rule::in(new Collection(vec[1, 2, 3, 4]));

        self::assertSame('in:"1","2","3","4"', $rule->__toString());

        $rule = new In(vec["a,b\nc,d"]);

        self::assertSame("in:\"a,b\nc,d\"", $rule->__toString());

        $rule = Rule::in(vec[1, 2, 3, 4]);

        self::assertSame('in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::in(new ValidationValues());

        self::assertSame('in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::in('1', '2', '3', '4');

        self::assertSame('in:"1","2","3","4"', $rule->__toString());

        $rule = new In('1', '2', '3', '4');

        self::assertSame('in:"1","2","3","4"', $rule->__toString());

        $rule = Rule::in(vec[ValidationStringStatus::done]);

        self::assertSame('in:"done"', $rule->__toString());

        $rule = Rule::in(vec[ValidationIntegerStatus::done]);

        self::assertSame('in:"2"', $rule->__toString());
    }

    public function testInRuleValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => Rule::in('foo', 'bar')],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => Rule::in('foo', 'bar')->__toString()],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec[Rule::in('bar', 'baz')]],
        );
        self::assertFalse($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['required', Rule::in('foo', 'bar')]],
        );
        self::assertTrue($v->passes());
    }

    public function looseValues(): vec<vec<mixed>> {
        return vec[
            vec[' 1', false],
            vec['1 ', false],
            vec["\t1", false],
            vec["1\n", false],
            vec['01', false],
            vec['+1', false],
            vec['1.0', false],
            vec['1e0', false],
            vec['1', true],
        ];
    }

    <<DataProvider('looseValues')>>
    public function testInRuleIsNotLoosyBypassed(
        mixed $value,
        bool $expectation,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => $value],
            dict['x' => vec['in:1,2,3']],
        );

        self::assertSame($expectation, $v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_in_rule_test(): Awaitable<void> {
    await (new ValidationInRuleTest())->run();
}
