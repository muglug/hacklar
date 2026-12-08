namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\RequiredUnless;

/**
 * Port of laravel/framework tests/Validation/ValidationRequiredUnlessRuleTest.php.
 *
 * Left out: testInvalidConditionThrows, as RequiredUnless's RuleCondition
 * type rejects non-boolean, non-closure conditions statically.
 */
final class ValidationRequiredUnlessRuleTest extends TestCase {
    private Translator $translator;

    public function __construct() {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    public function testInstanceOf(): void {
        self::assertInstanceOf(
            RequiredUnless::class,
            Rule::requiredUnless(true),
        );
    }

    public function testBooleanConditionTrue(): void {
        $rule = Rule::requiredUnless(true);
        self::assertSame('', $rule->__toString());
    }

    public function testBooleanConditionFalse(): void {
        $rule = Rule::requiredUnless(false);
        self::assertSame('required', $rule->__toString());
    }

    public function testBooleanConditionNull(): void {
        $rule = Rule::requiredUnless(null);
        self::assertSame('required', $rule->__toString());
    }

    public function testClosureConditionTrue(): void {
        $rule = Rule::requiredUnless(() ==> true);
        self::assertSame('', $rule->__toString());
    }

    public function testClosureConditionFalse(): void {
        $rule = Rule::requiredUnless(() ==> false);
        self::assertSame('required', $rule->__toString());
    }

    public function testFieldIsRequiredWhenConditionFalse(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor'],
            dict[
                'name' => 'required|string',
                'age' => vec[Rule::requiredUnless(false), 'integer'],
            ],
        );

        self::assertTrue($validator->fails());
    }

    public function testFieldIsOptionalWhenConditionTrue(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor'],
            dict[
                'name' => 'required|string',
                'age' => vec[Rule::requiredUnless(true), 'integer'],
            ],
        );

        self::assertTrue($validator->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_required_unless_rule_test(): Awaitable<void> {
    await (new ValidationRequiredUnlessRuleTest())->run();
}
