namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\ExcludeUnless;

/**
 * Port of laravel/framework tests/Validation/ValidationExcludeUnlessRuleTest.php.
 *
 * Left out: testInvalidConditionThrows, as ExcludeUnless's RuleCondition
 * type rejects non-boolean, non-closure conditions statically.
 */
final class ValidationExcludeUnlessRuleTest extends TestCase {
    private Translator $translator;

    public function __construct() {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    public function testInstanceOf(): void {
        self::assertInstanceOf(ExcludeUnless::class, Rule::excludeUnless(true));
    }

    public function testBooleanConditionTrue(): void {
        $rule = Rule::excludeUnless(true);
        self::assertSame('', $rule->__toString());
    }

    public function testBooleanConditionFalse(): void {
        $rule = Rule::excludeUnless(false);
        self::assertSame('exclude', $rule->__toString());
    }

    public function testClosureConditionTrue(): void {
        $rule = Rule::excludeUnless(() ==> true);
        self::assertSame('', $rule->__toString());
    }

    public function testClosureConditionFalse(): void {
        $rule = Rule::excludeUnless(() ==> false);
        self::assertSame('exclude', $rule->__toString());
    }

    public function testFieldIsExcludedWhenConditionFalse(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor', 'extra' => 'value'],
            dict[
                'name' => 'required|string',
                'extra' => vec[Rule::excludeUnless(false), 'string'],
            ],
        );

        self::assertTrue($validator->passes());
        self::assertFalse(C\contains_key($validator->validated(), 'extra'));
    }

    public function testFieldIsKeptWhenConditionTrue(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor', 'extra' => 'value'],
            dict[
                'name' => 'required|string',
                'extra' => vec[Rule::excludeUnless(true), 'string'],
            ],
        );

        self::assertTrue($validator->passes());
        self::assertArrayHasKey('extra', $validator->validated());
    }
}

<<__EntryPoint>>
async function laravel_validation_exclude_unless_rule_test(): Awaitable<void> {
    await (new ValidationExcludeUnlessRuleTest())->run();
}
