namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationRuleContainsTest.php.
 *
 * Hack enum values are their backing values, so the enum cases pass the
 * enum constants directly. Left out: the ArrayKeys case, as Hack has no
 * unbacked enums.
 */
final class ValidationRuleContainsTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = Rule::contains('Taylor');
        self::assertSame('contains:"Taylor"', $rule->__toString());

        $rule = Rule::contains('Taylor', 'Abigail');
        self::assertSame('contains:"Taylor","Abigail"', $rule->__toString());

        $rule = Rule::contains(vec['Taylor', 'Abigail']);
        self::assertSame('contains:"Taylor","Abigail"', $rule->__toString());

        $rule = Rule::contains(new Collection(vec['Taylor', 'Abigail']));
        self::assertSame('contains:"Taylor","Abigail"', $rule->__toString());

        $rule = Rule::contains(vec[
            ValidationArrayKeysBacked::key_1,
            ValidationArrayKeysBacked::key_2,
        ]);
        self::assertSame('contains:"key_1","key_2"', $rule->__toString());

        $rule = Rule::contains(vec['Taylor', 'Taylor']);
        self::assertSame('contains:"Taylor","Taylor"', $rule->__toString());

        $rule = Rule::contains(vec[1, 2, 3]);
        self::assertSame('contains:"1","2","3"', $rule->__toString());

        $rule = Rule::contains(vec['"foo"', '"bar"', '"baz"']);
        self::assertSame(
            'contains:"""foo""","""bar""","""baz"""',
            $rule->__toString(),
        );
    }

    public function testContainsValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        // Test fails when value is string
        $v = new Validator(
            $trans,
            dict['roles' => 'admin'],
            dict['roles' => Rule::contains('editor')],
        );
        self::assertTrue($v->fails());

        // Test passes when array contains the value
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::contains('admin')],
        );
        self::assertTrue($v->passes());

        // Test fails when array doesn't contain all the values
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::contains(vec['admin', 'editor'])],
        );
        self::assertTrue($v->fails());

        // Test fails when array doesn't contain all the values (using multiple arguments)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::contains('admin', 'editor')],
        );
        self::assertTrue($v->fails());

        // Test passes when array contains all the values
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user', 'editor']],
            dict['roles' => Rule::contains(vec['admin', 'editor'])],
        );
        self::assertTrue($v->passes());

        // Test passes when array contains all the values (using multiple arguments)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user', 'editor']],
            dict['roles' => Rule::contains('admin', 'editor')],
        );
        self::assertTrue($v->passes());

        // Test fails when array doesn't contain the value
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::contains('editor')],
        );
        self::assertTrue($v->fails());

        // Test fails when array doesn't contain any of the values
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::contains(vec['editor', 'manager'])],
        );
        self::assertTrue($v->fails());

        // Test with empty array
        $v = new Validator(
            $trans,
            dict['roles' => vec[]],
            dict['roles' => Rule::contains('admin')],
        );
        self::assertTrue($v->fails());

        // Test with nullable field
        $v = new Validator(
            $trans,
            dict['roles' => null],
            dict['roles' => vec['nullable', Rule::contains('admin')]],
        );
        self::assertTrue($v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_rule_contains_test(): Awaitable<void> {
    await (new ValidationRuleContainsTest())->run();
}
