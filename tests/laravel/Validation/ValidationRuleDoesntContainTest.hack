namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationRuleDoesntContainTest.php.
 *
 * Hack enum values are their backing values, so the enum cases pass the
 * enum constants directly. The #[TestWith] rows become data providers,
 * and testDoesntContainRuleHandlesObjects's anonymous Stringable class is
 * ValidationRuleDoesntContainTestStringable. Left out: the ArrayKeys case,
 * as Hack has no unbacked enums.
 */
final class ValidationRuleDoesntContainTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = Rule::doesntContain('Taylor');
        self::assertSame('doesnt_contain:"Taylor"', $rule->__toString());

        $rule = Rule::doesntContain('Taylor', 'Abigail');
        self::assertSame(
            'doesnt_contain:"Taylor","Abigail"',
            $rule->__toString(),
        );

        $rule = Rule::doesntContain(vec['Taylor', 'Abigail']);
        self::assertSame(
            'doesnt_contain:"Taylor","Abigail"',
            $rule->__toString(),
        );

        $rule = Rule::doesntContain(new Collection(vec['Taylor', 'Abigail']));
        self::assertSame(
            'doesnt_contain:"Taylor","Abigail"',
            $rule->__toString(),
        );

        $rule = Rule::doesntContain(vec[
            ValidationArrayKeysBacked::key_1,
            ValidationArrayKeysBacked::key_2,
        ]);
        self::assertSame('doesnt_contain:"key_1","key_2"', $rule->__toString());

        $rule = Rule::doesntContain(vec['Taylor', 'Taylor']);
        self::assertSame(
            'doesnt_contain:"Taylor","Taylor"',
            $rule->__toString(),
        );

        $rule = Rule::doesntContain(vec[1, 2, 3]);
        self::assertSame('doesnt_contain:"1","2","3"', $rule->__toString());

        $rule = Rule::doesntContain(vec['"foo"', '"bar"', '"baz"']);
        self::assertSame(
            'doesnt_contain:"""foo""","""bar""","""baz"""',
            $rule->__toString(),
        );
    }

    public function testDoesntContainValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        // Test fails when value is string
        $v = new Validator(
            $trans,
            dict['roles' => 'admin'],
            dict['roles' => Rule::doesntContain('admin')],
        );
        self::assertTrue($v->fails());

        // Test fails when array contains the value
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::doesntContain('admin')],
        );
        self::assertTrue($v->fails());

        // Test fails when array contains all the values (using array argument)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::doesntContain(vec['admin', 'editor'])],
        );
        self::assertTrue($v->fails());

        // Test fails when array contains some of the values (using multiple arguments)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::doesntContain('subscriber', 'admin')],
        );
        self::assertTrue($v->fails());

        // Test passes when array does not contain any value
        $v = new Validator(
            $trans,
            dict['roles' => vec['subscriber', 'guest']],
            dict['roles' => Rule::doesntContain(vec['admin', 'editor'])],
        );
        self::assertTrue($v->passes());

        // Test fails when array includes a value (using string-like format)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => 'doesnt_contain:admin'],
        );
        self::assertTrue($v->fails());

        // Test passes when array doesn't include a value (using string-like format)
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => 'doesnt_contain:editor'],
        );
        self::assertTrue($v->passes());

        // Test fails when array doesn't contain the value
        $v = new Validator(
            $trans,
            dict['roles' => vec['admin', 'user']],
            dict['roles' => Rule::doesntContain('admin')],
        );
        self::assertTrue($v->fails());

        // Test with empty array
        $v = new Validator(
            $trans,
            dict['roles' => vec[]],
            dict['roles' => Rule::doesntContain('admin')],
        );
        self::assertTrue($v->passes());

        // Test with nullable field
        $v = new Validator(
            $trans,
            dict['roles' => null],
            dict['roles' => vec['nullable', Rule::doesntContain('admin')]],
        );
        self::assertTrue($v->passes());
    }

    public function looseComparisonValues(): vec<vec<mixed>> {
        return vec[
            vec[vec['0e123'], true],
            vec[vec['0'], false],
        ];
    }

    <<DataProvider('looseComparisonValues')>>
    public function testDoesntContainRuleDoesNotUseLooseComparisons(
        mixed $value,
        bool $expectation,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => $value],
            dict['x' => vec['doesnt_contain:0']],
        );

        self::assertSame($expectation, $v->passes());
    }

    public function typedListedValues(): vec<vec<mixed>> {
        return vec[
            vec[vec[1], 'doesnt_contain:1'],
            vec[vec[1.0], 'doesnt_contain:1'],
            vec[vec[true], 'doesnt_contain:1'],
            vec[vec['2', 1], 'doesnt_contain:1'],
            vec[vec[1.5], 'doesnt_contain:1.5'],
            vec[vec[0], 'doesnt_contain:0'],
            vec[vec[1], 'doesnt_contain:3,1'],
        ];
    }

    <<DataProvider('typedListedValues')>>
    public function testDoesntContainRuleFailsForTypedValues(
        mixed $value,
        string $rule,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => $value],
            dict['x' => vec['array', $rule]],
        );

        self::assertTrue($v->fails());
    }

    public function testDoesntContainRuleFailsForTypedValuesUsingRuleObject(
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => vec[1]],
            dict['x' => vec['array', Rule::doesntContain(vec[1])]],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['x' => vec[2, 3]],
            dict['x' => vec['array', Rule::doesntContain(vec[1])]],
        );
        self::assertTrue($v->passes());
    }

    public function typedUnlistedValues(): vec<vec<mixed>> {
        return vec[
            vec[vec[2], 'doesnt_contain:1'],
            vec[vec[11], 'doesnt_contain:1'],
            vec[vec[false], 'doesnt_contain:0'],
            vec[vec[null], 'doesnt_contain:0'],
            vec[vec[vec['1']], 'doesnt_contain:1'],
        ];
    }

    <<DataProvider('typedUnlistedValues')>>
    public function testDoesntContainRulePassesForTypedValuesThatAreNotListed(
        mixed $value,
        string $rule,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => $value],
            dict['x' => vec['array', $rule]],
        );

        self::assertTrue($v->passes());
    }

    public function testDoesntContainRuleHandlesObjects(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['x' => vec[new \stdClass()]],
            dict['x' => vec['array', 'doesnt_contain:1']],
        );
        self::assertTrue($v->passes());

        $stringable = new ValidationRuleDoesntContainTestStringable();

        $v = new Validator(
            $trans,
            dict['x' => vec[$stringable]],
            dict['x' => vec['array', 'doesnt_contain:admin']],
        );
        self::assertTrue($v->fails());
    }
}

final class ValidationRuleDoesntContainTestStringable {
    public function __toString(): string {
        return 'admin';
    }
}

<<__EntryPoint>>
async function laravel_validation_rule_doesnt_contain_test(): Awaitable<void> {
    await (new ValidationRuleDoesntContainTest())->run();
}
