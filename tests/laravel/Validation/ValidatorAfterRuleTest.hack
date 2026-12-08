namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\AfterRule;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

// Laravel's invokable after rule. Hack cannot invoke objects, so it
// implements HackCompat\Validation\AfterRule.
final class ValidatorAfterRuleTestInvokableAfterRule implements AfterRule {
    public function after(Validator $validator): void {
        $validator->errors()->add('invokableAfterRule', 'true');
    }
}

final class ValidatorAfterRuleTestAfterMethodRule implements AfterRule {
    public function after(Validator $validator): void {
        $validator->errors()->add('afterMethodRule', 'true');
    }
}

/**
 * Port of laravel/framework tests/Validation/ValidatorAfterRuleTest.php.
 *
 * Validator::after() takes closures and HackCompat\Validation\AfterRule
 * objects; Laravel's invokable object and object with an after() method
 * both implement AfterRule here, as Hack cannot invoke objects or test for
 * methods.
 */
final class ValidatorAfterRuleTest extends TestCase {
    public function testAfterAcceptsArrayOfRules(): void {
        $validator = new Validator(
            new Translator(new ArrayLoader(), 'en'),
            dict[],
            dict[],
        );

        $validator->after(vec[
            (Validator $validator) ==> {
                $validator->errors()->add('closure', 'true');
            },
            new ValidatorAfterRuleTestInvokableAfterRule(),
            new ValidatorAfterRuleTestAfterMethodRule(),
        ])
            ->messages()
            ->messages();

        self::assertSame(
            dict[
                'closure' => vec['true'],
                'invokableAfterRule' => vec['true'],
                'afterMethodRule' => vec['true'],
            ],
            $validator->messages()->messages(),
        );
    }
}

<<__EntryPoint>>
async function laravel_validator_after_rule_test(): Awaitable<void> {
    await (new ValidatorAfterRuleTest())->run();
}
