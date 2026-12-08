namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Validation/ValidationAddFailureTest.php.
 *
 * Left out: testAddFailureExists, which checks method_exists() and
 * is_callable(); the typechecker guarantees addFailure() exists. The
 * messages are read from the decoded toJson() as a dict.
 */
final class ValidationAddFailureTest extends TestCase {
    // Making Validator using ValidationValidatorTest's translator.
    public function makeValidator(): Validator {
        $trans = new Translator(new ArrayLoader(), 'en');

        return new Validator(
            $trans,
            dict['foo' => dict['bar' => dict['baz' => '']]],
            dict['foo.bar.baz' => 'sometimes|required'],
        );
    }

    public function testAddFailureIsFunctional(): void {
        $attribute = 'Eugene';
        $validator = $this->makeValidator();
        $validator->addFailure($attribute, 'not_in');
        $messages = self::decode($validator->messages()->toJson());
        // initial data in messages is lost
        self::assertSame(
            'validation.required',
            (($messages['foo.bar.baz'] ?? null) as vec<_>)[0],
        );
        // new data in messages was not added
        self::assertSame(
            'validation.not_in',
            (($messages[$attribute] ?? null) as vec<_>)[0],
        );
    }

    private static function decode(string $json): dict<arraykey, mixed> {
        $decoded = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? dict($decoded) : dict[];
    }
}

<<__EntryPoint>>
async function laravel_validation_add_failure_test(): Awaitable<void> {
    await (new ValidationAddFailureTest())->run();
}
