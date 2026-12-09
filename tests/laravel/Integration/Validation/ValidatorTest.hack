namespace Hacklar\Test\Laravel\Integration\Validation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Integration/Validation/ValidatorTest.php.
 *
 * Left out:
 * - testExists, testUnique, testExistsAndUniqueCompareJsonPathValuesAsStrings
 *   and testUniqueWithCustomModelKey: the Hack Validator does not check
 *   exists and unique through a presence verifier in passes(); they run
 *   asynchronously through Validator::validateExists() over an executor
 *   (see ValidationExistsRuleTest), and the unique:Model class strings
 *   need constructing a model by name.
 */
final class ValidatorTest extends TestCase {
    public function testImplicitAttributeFormatting(): void {
        $translator = new Translator(new ArrayLoader(), 'en');
        $translator->addLines(
            dict['validation.string' => ':attribute must be a string!'],
            'en',
        );
        $validator = new Validator(
            $translator,
            dict[0 => dict['name' => 1]],
            dict['*.name' => 'string'],
        );
        $validator->setImplicitAttributesFormatter($attribute ==> {
            list($line, $attribute) = Str\split($attribute, '.');
            return Str\format('%s at line %d', $attribute, (int)$line + 1);
        });

        $validator->passes();

        self::assertSame(
            'name at line 1 must be a string!',
            $validator->getMessageBag()->all()[0],
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_validator_test(
): Awaitable<void> {
    await (new ValidatorTest())->run();
}
