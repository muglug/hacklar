namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationArrayRuleTest.php.
 *
 * Laravel's (object) casts are a named object with a public property.
 * Left out: the unbacked ArrayKeys enum case, as Hack has no unbacked
 * enums (the backed enum case is kept).
 */
final class ValidationArrayRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = Rule::array();

        self::assertSame('array', $rule->__toString());

        $rule = Rule::array(vec[]);
        self::assertSame('array', $rule->__toString());

        $rule = Rule::array('key_1', 'key_2', 'key_3');

        self::assertSame('array:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::array(vec['key_1', 'key_2', 'key_3']);

        self::assertSame('array:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::array(new Collection(vec['key_1', 'key_2', 'key_3']));

        self::assertSame('array:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::array(vec[
            ValidationArrayKeysBacked::key_1,
            ValidationArrayKeysBacked::key_2,
            ValidationArrayKeysBacked::key_3,
        ]);

        self::assertSame('array:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::array(vec['key_1', 'key_1']);
        self::assertSame('array:key_1,key_1', $rule->__toString());

        $rule = Rule::array(vec[1, 2, 3]);
        self::assertSame('array:1,2,3', $rule->__toString());
    }

    public function testItCorrectlyFormatsTheSizeConstraints(): void {
        self::assertSame('array|min:1', Rule::array()->min(1)->__toString());
        self::assertSame('array|max:5', Rule::array()->max(5)->__toString());
        self::assertSame(
            'array|between:1,5',
            Rule::array()->between(1, 5)->__toString(),
        );
        self::assertSame(
            'array|size:3',
            Rule::array()->exactly(3)->__toString(),
        );
        self::assertSame(
            'array|min:1|max:5',
            Rule::array()->min(1)->max(5)->__toString(),
        );
        self::assertSame(
            'array|min:1',
            Rule::array()->min(1)->min(1)->__toString(),
        );
        self::assertSame(
            'array:key_1,key_2|min:1',
            Rule::array(vec['key_1', 'key_2'])->min(1)->__toString(),
        );
    }

    public function testSizeValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['foo' => vec[]],
            dict['foo' => Rule::array()->min(1)],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar']],
            dict['foo' => Rule::array()->min(1)],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz']],
            dict['foo' => Rule::array()->max(1)],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz']],
            dict['foo' => Rule::array()->between(1, 2)],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz', 'qux']],
            dict['foo' => Rule::array()->between(1, 2)],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz']],
            dict['foo' => Rule::array()->exactly(2)],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar']],
            dict['foo' => Rule::array()->exactly(2)],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_2' => 'baz']],
            dict['foo' => Rule::array(vec['key_1'])->min(1)],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar']],
            dict['foo' => vec['required', Rule::array(vec['key_1'])->max(1)]],
        );
        self::assertTrue($v->passes());
    }

    public function testArrayValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['foo' => 'not an array'],
            dict['foo' => Rule::array()],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => new ValidationArrayRuleTestObject('bar')],
            dict['foo' => Rule::array()],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => null],
            dict['foo' => vec['nullable', Rule::array()]],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec[]],
            dict['foo' => Rule::array()],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => vec[]]],
            dict['foo' => Rule::array(vec['key_1'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar']],
            dict['foo' => Rule::array()->__toString()],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_2' => '']],
            dict['foo' => Rule::array(vec['key_1', 'key_2'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_2' => '']],
            dict['foo' => vec['required', Rule::array(vec['key_1', 'key_2'])]],
        );
        self::assertTrue($v->passes());
    }
}

// Laravel's (object) ['key_1' => 'bar'].
final class ValidationArrayRuleTestObject {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What the (object) cast holds. */
        public string $key_1,
    ) {}
}

<<__EntryPoint>>
async function laravel_validation_array_rule_test(): Awaitable<void> {
    await (new ValidationArrayRuleTest())->run();
}
