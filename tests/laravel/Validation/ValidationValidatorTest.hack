namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\Rules;
use type Illuminate\Support\Arr;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{
    ValidationException,
    ValidationRuleParser,
    Validator,
};

/**
 * Port of the tests in laravel/framework tests/Validation/ValidationValidatorTest.php
 * that build validators from data, rule strings, custom messages and
 * attribute names, and translators, converted mechanically from the
 * upstream file.
 *
 * Rule strings ("required|max:5") go to the Validator, which parses them
 * with the ported ValidationRuleParser; validator() reads the array form
 * ['min', 3] with ValidationRuleParser::parse(). Custom messages and attribute names are flat dicts here, so nested
 * arrays such as ['max' => ['string' => ...]] become "max.string" keys.
 * Upstream's translator is an Illuminate\Translation\Translator over an
 * empty ArrayLoader, so a test that passes no translator gets the
 * validator's default English lines instead.
 *
 * Data providers are inlined as loops; anonymous rule classes are named
 * classes at the end of the file; Symfony's File is an UploadedFile; and
 * mocked file sizes, extensions and MIME types are temporary files of that
 * size or with that format's magic bytes.
 *
 * Left out:
 * - testClassBasedCustomReplacers, testClassBasedCustomValidators and
 *   testClassBasedCustomValidatorsUsingConventionalMethod: "Class@method"
 *   strings resolved through the container; extensions and replacers are
 *   closures here.
 * - testValidateEmailWithCustomClassCheck: an email validation class named
 *   in the rule string and built by name.
 * - testCustomExceptionMustExtendValidationException: setException() takes
 *   a typed factory, so a non-ValidationException class cannot be passed.
 * - testValidateCurrentPassword: Mockery doubles of the container, guard
 *   and hasher, with nothing observable beyond them.
 * - testValidateUnique, testValidateUniqueAndExistsSendsCorrectFieldNameToDBWithArrays,
 *   testValidationExists and testValidationExistsIsNotCalledUnnecessarily:
 *   the presence verifier is asynchronous, so the synchronous passes()
 *   does not run the exists and unique rules; they run through the awaited
 *   Validator::validateExists() and validateUnique().
 * - testFakedDnsLookupsCanBeToggledAndAreFlushed: reads the protected
 *   static flag by reflection.
 * - testDateEqualsRespectsCarbonTestNowWhenParameterIsRelative: there is no
 *   Carbon::setTestNow().
 * - testItemAwareSometimesAddingRules: sometimes() callbacks take the input
 *   dict only, not Laravel's item-aware second Fluent argument.
 *
 * testParsingTablesFromModels keeps its table and connection cases;
 * tables are named here, so the model class cases are left out.
 * testGuessingQueryColumns checks getQueryColumn and guessColumnForQuery
 * as the unique and exists rules call them.
 */
final class ValidationValidatorTest extends TestCase {
    public function testValidateEmptyStringsAlwaysPasses(): void {
        $v = self::validator(
            dict['x' => ''],
            dict['x' => 'size:10|array|integer|min:5'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => ''], dict['x' => 'array']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => ''], dict['x' => 'integer']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => ''], dict['x' => 'min:5']);
        self::assertTrue($v->passes());
    }

    public function testEmptyExistingAttributesAreValidated(): void {
        $v = self::validator(dict['x' => ''], dict['x' => 'array']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => vec[]], dict['x' => 'boolean']);
        self::assertTrue($v->fails());
        $v = self::validator(dict['x' => vec[]], dict['x' => 'numeric']);
        self::assertTrue($v->fails());
        $v = self::validator(dict['x' => vec[]], dict['x' => 'integer']);
        self::assertTrue($v->fails());
        $v = self::validator(dict['x' => vec[]], dict['x' => 'string']);
        self::assertTrue($v->fails());
        $v = self::validator(vec[], dict[
            'x' => 'string',
            'y' => 'numeric',
            'z' => 'integer',
            'a' => 'boolean',
            'b' => 'array',
        ]);
        self::assertTrue($v->passes());
    }

    public function testValidateFilled(): void {
        $v = self::validator(vec[], dict['name' => 'filled']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['name' => ''], dict['name' => 'filled']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => 1], vec[]]],
            dict['foo.*.id' => 'filled'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => '']]],
            dict['foo.*.id' => 'filled'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => null]]],
            dict['foo.*.id' => 'filled'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidatePresent(): void {
        $v = self::validator(vec[], dict['name' => 'present']);
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['name' => 'present|nullable']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => null],
            dict['name' => 'present|nullable'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(dict['name' => ''], dict['name' => 'present']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => 1], dict['name' => 'a']]],
            dict['foo.*.id' => 'present'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => 1], vec[]]],
            dict['foo.*.id' => 'present'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => 1], dict['id' => '']]],
            dict['foo.*.id' => 'present'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => 1], dict['id' => null]]],
            dict['foo.*.id' => 'present'],
        );
        self::assertTrue($v->passes());
    }

    public function testRequiredWithAll(): void {
        $v = self::validator(
            dict['first' => 'foo'],
            dict['last' => 'required_with_all:first,foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['first' => 'foo'],
            dict['last' => 'required_with_all:first'],
        );
        self::assertFalse($v->passes());
    }

    public function testRequiredIfArrayToStringConversationErrorException(
    ): void {
        $v = self::validator(
            dict['is_customer' => 1, 'fullname' => null],
            dict[
                'is_customer' => 'required|boolean',
                'fullname' => 'required_if:is_customer,true',
            ],
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['is_customer' => vec['test'], 'fullname' => null],
            dict[
                'is_customer' => 'required|boolean',
                'fullname' => 'required_if:is_customer,true',
            ],
        );
        self::assertTrue($v->fails());
    }

    public function testValidateHexColor(): void {
        $v = self::validator(
            dict['color' => '#FFF'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#FFFF'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#FFFFFF'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#FF000080'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#FF000080'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#00FF0080'],
            dict['color' => 'hex_color'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['color' => '#GGG'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#GGGG'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#123AB'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#GGGGGG'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#GGGGGGG'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#FFGG00FF'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['color' => '#00FF008X'],
            dict['color' => 'hex_color'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateConfirmed(): void {
        $v = self::validator(
            dict['password' => 'foo'],
            dict['password' => 'Confirmed'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['password' => 'foo', 'password_confirmation' => 'bar'],
            dict['password' => 'Confirmed'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['password' => 'foo', 'password_confirmation' => 'foo'],
            dict['password' => 'Confirmed'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['password' => '1e2', 'password_confirmation' => '100'],
            dict['password' => 'Confirmed'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['password' => 'foo', 'passwordConfirmation' => 'foo'],
            dict['password' => 'Confirmed:passwordConfirmation'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['password' => 'foo', 'passwordConfirmation' => 'bar'],
            dict['password' => 'Confirmed:passwordConfirmation'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateSame(): void {
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Same:baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'bar'], dict['foo' => 'Same:baz']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'bar'],
            dict['foo' => 'Same:baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '1e2', 'baz' => '100'],
            dict['foo' => 'Same:baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => null, 'baz' => null],
            dict['foo' => 'Same:baz'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateDifferent(): void {
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Different:baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => null],
            dict['foo' => 'Different:baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'Different:baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'bar'],
            dict['foo' => 'Different:baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1e2', 'baz' => '100'],
            dict['foo' => 'Different:baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'fuu' => 'baa', 'baz' => 'boom'],
            dict['foo' => 'Different:fuu,baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Different:fuu,baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar', 'fuu' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Different:fuu,baz'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateAccepted(): void {
        $v = self::validator(dict['foo' => 'no'], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'off'], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => null], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '0'], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => false], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'false'], dict['foo' => 'Accepted']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'yes'], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 'on'], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => true], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 'true'], dict['foo' => 'Accepted']);
        self::assertTrue($v->passes());
    }

    public function testValidateRequiredAcceptedIf(): void {
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'baz'],
            dict['bar' => 'required_if_accepted:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'baz'],
            dict['bar' => 'required_if_accepted:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'no', 'bar' => ''],
            dict['bar' => 'required_if_accepted:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => ''],
            dict['bar' => 'required_if_accepted:foo'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateRequiredIfDeclined(): void {
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'baz'],
            dict['bar' => 'required_if_declined:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'baz'],
            dict['bar' => 'required_if_declined:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => ''],
            dict['bar' => 'required_if_declined:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'no', 'bar' => ''],
            dict['bar' => 'required_if_declined:foo'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateDeclined(): void {
        $v = self::validator(dict['foo' => 'yes'], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'on'], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => null], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => true], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'true'], dict['foo' => 'Declined']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'no'], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 'off'], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '0'], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => false], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 'false'], dict['foo' => 'Declined']);
        self::assertTrue($v->passes());
    }

    public function testValidateDoesntEndWith(): void {
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'doesnt_end_with:hello'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'doesnt_end_with:world'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateStartsWithDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array', 'value']],
            dict['x' => 'starts_with:arr'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'starts_with:1']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'starts_with:2']);
        self::assertFalse($v->passes());
    }

    public function testValidateEndsWithDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array', 'value']],
            dict['x' => 'ends_with:ue'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'ends_with:3']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'ends_with:2']);
        self::assertFalse($v->passes());
    }

    public function testValidateDoesntStartWithDoesNotThrowOnNonStringValue(
    ): void {
        $v = self::validator(
            dict['x' => vec['array', 'value']],
            dict['x' => 'doesnt_start_with:arr'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 123],
            dict['x' => 'doesnt_start_with:0'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 123],
            dict['x' => 'doesnt_start_with:1'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateDoesntEndWithDoesNotThrowOnNonStringValue(
    ): void {
        $v = self::validator(
            dict['x' => vec['array', 'value']],
            dict['x' => 'doesnt_end_with:ue'],
        );
        self::assertFalse($v->passes());
        $v =
            self::validator(dict['x' => 123], dict['x' => 'doesnt_end_with:0']);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['x' => 123], dict['x' => 'doesnt_end_with:3']);
        self::assertFalse($v->passes());
    }

    public function testValidateLowercaseDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'lowercase'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateUppercaseDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'uppercase'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateAsciiDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(dict['x' => vec['array']], dict['x' => 'ascii']);
        self::assertFalse($v->passes());
    }

    public function testValidateHexColorDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'hex_color'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateMaxDigitsDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'max_digits:5'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'max_digits:5']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => 123456], dict['x' => 'max_digits:5']);
        self::assertFalse($v->passes());
    }

    public function testValidateMinDigitsDoesNotThrowOnNonStringValue(): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'min_digits:1'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'min_digits:2']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => 1], dict['x' => 'min_digits:2']);
        self::assertFalse($v->passes());
    }

    public function testValidateDigitsBetweenDoesNotThrowOnNonStringValue(
    ): void {
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'digits_between:1,10'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateDoesntStartWith(): void {
        $v = self::validator(
            dict['x' => 'world hello'],
            dict['x' => 'doesnt_start_with:hello'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'doesnt_start_with:hello'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateString(): void {
        $v = self::validator(dict['x' => 'aslsdlks'], dict['x' => 'string']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => dict['blah' => 'test']],
            dict['x' => 'string'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateBoolean(): void {
        $v = self::validator(dict['foo' => 'no'], dict['foo' => 'Boolean']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'yes'], dict['foo' => 'Boolean']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'false'], dict['foo' => 'Boolean']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'true'], dict['foo' => 'Boolean']);
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => false], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => true], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '0'], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Boolean']);
        self::assertTrue($v->passes());
    }

    public function testValidateBooleanStrict(): void {
        $v = self::validator(
            dict['foo' => false],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => true],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'no'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'yes'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'false'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'true'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Boolean:strict']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '1'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Boolean:strict']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '0'],
            dict['foo' => 'Boolean:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Boolean:strict']);
        self::assertFalse($v->passes());
    }

    public function testValidateBool(): void {
        $v = self::validator(dict['foo' => 'no'], dict['foo' => 'Bool']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'yes'], dict['foo' => 'Bool']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'false'], dict['foo' => 'Bool']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'true'], dict['foo' => 'Bool']);
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => false], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => true], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '0'], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Bool']);
        self::assertTrue($v->passes());
    }

    public function testValidateBoolStrict(): void {
        $v =
            self::validator(dict['foo' => false], dict['foo' => 'Bool:strict']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => true], dict['foo' => 'Bool:strict']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => 'no'], dict['foo' => 'Bool:strict']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'yes'], dict['foo' => 'Bool']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'false'],
            dict['foo' => 'Bool:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'true'],
            dict['foo' => 'Bool:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(vec[], dict['foo' => 'Bool:strict']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Bool:strict']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Bool:strict']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '0'], dict['foo' => 'Bool:strict']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 0], dict['foo' => 'Bool:strict']);
        self::assertFalse($v->passes());
    }

    public function testValidateNumeric(): void {
        $v = self::validator(dict['foo' => 'asdad'], dict['foo' => 'Numeric']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '1.23'], dict['foo' => 'Numeric']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '-1'], dict['foo' => 'Numeric']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Numeric']);
        self::assertTrue($v->passes());
    }

    public function testValidateNumericStrict(): void {
        $v = self::validator(
            dict['foo' => 'asdad'],
            dict['foo' => 'Numeric:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1.23'],
            dict['foo' => 'Numeric:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '-1'],
            dict['foo' => 'Numeric:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1'],
            dict['foo' => 'Numeric:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Numeric:strict']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 0.1],
            dict['foo' => 'Numeric:strict'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateInteger(): void {
        $v = self::validator(dict['foo' => 'asdad'], dict['foo' => 'Integer']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '1.23'], dict['foo' => 'Integer']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '-1'], dict['foo' => 'Integer']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Integer']);
        self::assertTrue($v->passes());
    }

    public function testValidateIntegerStrict(): void {
        $v = self::validator(
            dict['foo' => 'asdad'],
            dict['foo' => 'Integer:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1.23'],
            dict['foo' => 'Integer:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '-1'],
            dict['foo' => 'Integer:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1'],
            dict['foo' => 'Integer:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 0.1],
            dict['foo' => 'Integer:strict'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 1], dict['foo' => 'Integer:strict']);
        self::assertTrue($v->passes());
    }

    public function testValidateInt(): void {
        $v = self::validator(dict['foo' => 'asdad'], dict['foo' => 'Int']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '1.23'], dict['foo' => 'Int']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '-1'], dict['foo' => 'Int']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '1'], dict['foo' => 'Int']);
        self::assertTrue($v->passes());
    }

    public function testValidateDigits(): void {
        $v = self::validator(dict['foo' => '12345'], dict['foo' => 'Digits:5']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['foo' => '123'], dict['foo' => 'Digits:200']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => '+2.37'], dict['foo' => 'Digits:5']);
        self::assertTrue($v->fails());
        $v = self::validator(dict['foo' => '2e7'], dict['foo' => 'Digits:3']);
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '12345'],
            dict['foo' => 'digits_between:1,6'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'digits_between:1,10'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '123'],
            dict['foo' => 'digits_between:4,5'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '+12.3'],
            dict['foo' => 'digits_between:1,6'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['12345']],
            dict['foo' => 'digits_between:1,6'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '12345'],
            dict['foo' => 'min_digits:1'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'min_digits:1'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '123'],
            dict['foo' => 'min_digits:4'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '+12.3'],
            dict['foo' => 'min_digits:1'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '12345'],
            dict['foo' => 'max_digits:6'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'max_digits:10'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '123'],
            dict['foo' => 'max_digits:2'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '+12.3'],
            dict['foo' => 'max_digits:6'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateContains(): void {
        $v = self::validator(dict['name' => 0], dict['name' => 'contains:bar']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'contains:baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'contains:baz,buzz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'contains:foo,buzz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'contains:foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'contains:foo,bar'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateIn(): void {
        $v = self::validator(
            dict['name' => 'foo'],
            dict['name' => 'In:bar,baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['name' => 0], dict['name' => 'In:bar,baz']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => 'foo'],
            dict['name' => 'In:foo,baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'Array|In:foo,baz'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'qux']],
            dict['name' => 'Array|In:foo,baz,qux'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => vec['foo,bar', 'qux']],
            dict['name' => 'Array|In:"foo,bar",baz,qux'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => 'f"o"o'],
            dict['name' => 'In:"f""o""o",baz,qux'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => "a,b\nc,d"],
            dict['name' => "in:\"a,b\nc,d\""],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', 'bar']],
            dict['name' => 'Alpha|In:foo,bar'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['name' => vec['foo', vec[]]],
            dict['name' => 'Array|In:foo,bar'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateNotIn(): void {
        $v = self::validator(
            dict['name' => 'foo'],
            dict['name' => 'NotIn:bar,baz'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['name' => 'foo'],
            dict['name' => 'NotIn:foo,baz'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateIp(): void {
        $v = self::validator(dict['ip' => 'aslsdlks'], dict['ip' => 'Ip']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['ip' => '127.0.0.1'], dict['ip' => 'Ip']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['ip' => '127.0.0.1'], dict['ip' => 'Ipv4']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['ip' => '::1'], dict['ip' => 'Ipv6']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['ip' => '127.0.0.1'], dict['ip' => 'Ipv6']);
        self::assertTrue($v->fails());
        $v = self::validator(dict['ip' => '::1'], dict['ip' => 'Ipv4']);
        self::assertTrue($v->fails());
    }

    public function testValidateMacAddress(): void {
        $v =
            self::validator(dict['mac' => 'foo'], dict['mac' => 'mac_address']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['mac' => '01-23-45-67-89-ab'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01-23-45-67-89-AB'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01-23-45-67-89-aB'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01:23:45:67:89:ab'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01:23:45:67:89:AB'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01:23:45:67:89:aB'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['mac' => '01:23:45-67:89:aB'],
            dict['mac' => 'mac_address'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['mac' => 'xx:23:45:67:89:aB'],
            dict['mac' => 'mac_address'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['mac' => '0123.4567.89ab'],
            dict['mac' => 'mac_address'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateEmail(): void {
        $v = self::validator(dict['x' => 'aslsdlks'], dict['x' => 'Email']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => vec['not a string']],
            dict['x' => 'Email'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => new ValidationValidatorStringable('aslsdlks')],
            dict['x' => 'Email'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => new ValidationValidatorStringable('foo@gmail.com')],
            dict['x' => 'Email'],
        );
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['x' => 'foo@gmail.com'], dict['x' => 'Email']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => "\"foo\r\nBcc: victim@example.com\"@example.com"],
            dict['x' => 'Email'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateEmailWithInternationalCharacters(): void {
        $v = self::validator(
            dict['x' => 'foo@gmäil.com'],
            dict['x' => 'email'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateEmailWithStrictCheck(): void {
        $v = self::validator(
            dict['x' => 'foo@bar '],
            dict['x' => 'email:strict'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateEmailWithFilterCheck(): void {
        $v = self::validator(
            dict['x' => 'foo@bar'],
            dict['x' => 'email:filter'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'example@example.com'],
            dict['x' => 'email:filter'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'exämple@example.com'],
            dict['x' => 'email:filter'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'exämple@exämple.com'],
            dict['x' => 'email:filter'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateEmailWithFilterUnicodeCheck(): void {
        $v = self::validator(
            dict['x' => 'foo@bar'],
            dict['x' => 'email:filter_unicode'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'example@example.com'],
            dict['x' => 'email:filter_unicode'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'exämple@example.com'],
            dict['x' => 'email:filter_unicode'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'exämple@exämple.com'],
            dict['x' => 'email:filter_unicode'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateUrlWithProtocols(): void {
        $v = self::validator(
            dict['x' => 'foo://bar'],
            dict['x' => 'url:https,foo'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'http://laravel.com'],
            dict['x' => 'url:https'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'http://localhost'],
            dict['x' => 'url'],
        );
        self::assertTrue($v->passes());
    }

    public function testEmptyRulesSkipped(): void {
        $v = self::validator(
            dict['x' => 'aslsdlks'],
            dict['x' => vec['alpha', vec[], '']],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'aslsdlks'],
            dict['x' => '|||required|'],
        );
        self::assertTrue($v->passes());
    }

    public function testAlternativeFormat(): void {
        $v = self::validator(
            dict['x' => 'aslsdlks'],
            dict['x' => vec['alpha', vec['min', 3], vec['max', 10]]],
        );
        self::assertTrue($v->passes());
    }

    public function testNumericKeys(): void {
        $v = self::validator(dict['3' => 'aslsdlks'], dict[3 => 'required']);
        self::assertTrue($v->passes());
    }

    public function testValidateAlpha(): void {
        $v = self::validator(dict['x' => 'aslsdlks'], dict['x' => 'Alpha']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'x' => 'aslsdlks
1
1',
            ],
            dict['x' => 'Alpha'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'http://google.com'],
            dict['x' => 'Alpha'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコードを基盤技術と'],
            dict['x' => 'Alpha'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコード を基盤技術と'],
            dict['x' => 'Alpha'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार'],
            dict['x' => 'Alpha'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'आपका स्वागत है'],
            dict['x' => 'Alpha'],
        );
        self::assertFalse($v->passes());
        $v =
            self::validator(dict['x' => 'Continuación'], dict['x' => 'Alpha']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'ofreció su dimisión'],
            dict['x' => 'Alpha'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => '❤'], dict['x' => 'Alpha']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => '123'], dict['x' => 'Alpha']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'Alpha']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 'abc123'], dict['x' => 'Alpha']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => "abc\n"], dict['x' => 'Alpha']);
        self::assertFalse($v->passes());
    }

    public function testValidateAlphaNum(): void {
        $v =
            self::validator(dict['x' => 'asls13dlks'], dict['x' => 'AlphaNum']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'http://g232oogle.com'],
            dict['x' => 'AlphaNum'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => '१२३'], dict['x' => 'AlphaNum']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => '٧٨٩'], dict['x' => 'AlphaNum']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार'],
            dict['x' => 'AlphaNum'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => "abc\n"], dict['x' => 'AlphaNum']);
        self::assertFalse($v->passes());
    }

    public function testValidateAlphaDash(): void {
        $v = self::validator(
            dict['x' => 'asls1-_3dlks'],
            dict['x' => 'AlphaDash'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'http://-g232oogle.com'],
            dict['x' => 'AlphaDash'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार-_'],
            dict['x' => 'AlphaDash'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => '٧٨٩'], dict['x' => 'AlphaDash']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => "abc\n"], dict['x' => 'AlphaDash']);
        self::assertFalse($v->passes());
    }

    public function testValidateAlphaWithAsciiOption(): void {
        $v = self::validator(
            dict['x' => 'aslsdlks'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'x' => 'aslsdlks
1
1',
            ],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'http://google.com'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコードを基盤技術と'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコード を基盤技術と'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'आपका स्वागत है'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'Continuación'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ofreció su dimisión'],
            dict['x' => 'Alpha:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => '❤'], dict['x' => 'Alpha:ascii']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => '123'], dict['x' => 'Alpha:ascii']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 123], dict['x' => 'Alpha:ascii']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 'abc123'], dict['x' => 'Alpha:ascii']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => "abc\n"], dict['x' => 'Alpha:ascii']);
        self::assertFalse($v->passes());
    }

    public function testValidateAlphaNumWithAsciiOption(): void {
        $v = self::validator(
            dict['x' => 'asls13dlks'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'http://g232oogle.com'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコードを基盤技術と123'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => '१२३'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => '٧٨٩'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार'],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => "abc\n"],
            dict['x' => 'AlphaNum:ascii'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateAlphaDashWithAsciiOption(): void {
        $v = self::validator(
            dict['x' => 'asls1-_3dlks'],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'http://-g232oogle.com'],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'ユニコードを基盤技術と-_123'],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'नमस्कार-_'],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => '٧٨٩'],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => "abc\n"],
            dict['x' => 'AlphaDash:ascii'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezone(): void {
        $v = self::validator(dict['foo' => 'India'], dict['foo' => 'Timezone']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'Cairo'], dict['foo' => 'Timezone']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'UTC'], dict['foo' => 'Timezone']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'africa/windhoek'],
            dict['foo' => 'Timezone'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'GMT'], dict['foo' => 'Timezone']);
        self::assertFalse($v->passes());
        $v = self::validator(dict['foo' => 'GB'], dict['foo' => 'Timezone']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAfricaOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'America/New_York'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'africa/windhoek'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Africa'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAmericaOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'America/New_York'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'america/new_york'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:America'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAntarcticaOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Antarctica/Mawson'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'antarctica/mawson'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Antarctica'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithArcticOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Arctic/Longyearbyen'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'arctic/longyearbyen'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Arctic'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAsiaOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Asia/Tokyo'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'asia/tokyo'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Asia'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAtlanticOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Atlantic/Cape_Verde'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'atlantic/cape_verde'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Atlantic'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAustraliaOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Australia/Sydney'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'australia/sydney'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Australia'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithEuropeOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'europe/kyiv'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Europe'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithIndianOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Indian/Christmas'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'indian/christmas'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Indian'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithPacificOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Pacific/Fiji'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'pacific/fiji'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Pacific'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithUTCOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'utc'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
        $v =
            self::validator(dict['foo' => 'GB'], dict['foo' => 'Timezone:UTC']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:UTC'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAllOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Indian/Christmas'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'indian/christmas'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
        $v =
            self::validator(dict['foo' => 'GB'], dict['foo' => 'Timezone:All']);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:All'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithAllWithBCOption(): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Indian/Christmas'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'indian/christmas'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/London'],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:All_with_BC'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateTimezoneWithPerCountryOptionWithoutSpecifyingCountry(
    ): void {
        $v = self::validator(
            dict['foo' => 'India'],
            dict['foo' => 'Timezone:Per_country,IN'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Cairo'],
            dict['foo' => 'Timezone:Per_country,CA'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'UTC'],
            dict['foo' => 'Timezone:Per_country,GB'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Africa/Windhoek'],
            dict['foo' => 'Timezone:Per_country,NA'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kiev'],
            dict['foo' => 'Timezone:Per_country,UA'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:Per_country,UA'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'Europe/Kyiv'],
            dict['foo' => 'Timezone:Per_country,ua'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'utc'],
            dict['foo' => 'Timezone:Per_country,GB'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GMT'],
            dict['foo' => 'Timezone:Per_country,GB'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'GB'],
            dict['foo' => 'Timezone:Per_country,GB'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['this_is_not_a_timezone']],
            dict['foo' => 'Timezone:Per_country,GB'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateRegex(): void {
        $v = self::validator(
            dict['x' => 'asdasdf'],
            dict['x' => 'Regex:/^[a-z]+$/i'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'aasd234fsd1'],
            dict['x' => 'Regex:/^[a-z]+$/i'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(dict['x' => 'a,b'], dict['x' => 'Regex:/^a,b$/i']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => '12'], dict['x' => 'Regex:/^12$/i']);
        self::assertTrue($v->passes());
        $v = self::validator(dict['x' => 12], dict['x' => 'Regex:/^12$/i']);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => dict['y' => dict['z' => 'james']]],
            dict['x.*.z' => vec['Regex:/^(taylor|james)$/i']],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateNotRegex(): void {
        $v = self::validator(
            dict['x' => 'foo bar'],
            dict['x' => 'NotRegex:/[xyz]/i'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'foo xxx bar'],
            dict['x' => 'NotRegex:/[xyz]/i'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => 'foo bar'],
            dict['x' => 'NotRegex:/x{3,}/i'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => "foo\xFF"],
            dict['x' => 'NotRegex:/foo/u'],
        );
        self::assertFalse($v->passes());
    }

    public function testParsingArrayKeysWithDotWhenTestingExistence(): void {
        $v = self::validator(
            dict['foo' => '', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'required_with:bar.foo\.bar'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'required_with_all:bar.foo\.bar'],
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'valid', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'required_without:bar.foo\.bar'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'valid', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'required_without_all:bar.foo\.bar'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'valid', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'same:bar.foo\.bar'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '', 'bar' => dict['foo.bar' => 'valid']],
            dict['foo' => 'required_unless:bar.foo\.bar,valid'],
        );
        self::assertTrue($v->passes());
    }

    public function testPassingSlashVulnerability(): void {
        $v = self::validator(
            dict[
                'matrix' =>
                    dict['\\' => vec['invalid'], '1\\' => vec['invalid']],
            ],
            dict['matrix.*.*' => 'integer'],
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['matrix' => dict['\\' => vec[1], '1\\' => vec[1]]],
            dict['matrix.*.*' => 'integer'],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => dict['bar' => 'valid'],
                'foo.bar' => 'invalid',
                'foo->bar' => 'valid',
            ],
            dict['foo\.bar' => 'required|in:valid'],
        );
        self::assertTrue($v->fails());
    }

    public function testCoveringEmptyKeys(): void {
        $v = self::validator(
            dict['foo' => dict['' => dict['bar' => '']]],
            dict['foo.*.bar' => 'required'],
        );
        self::assertTrue($v->fails());
    }

    public function testValidateImplicitEachWithAsterisksBeforeAndAfter(
    ): void {
        $v = self::validator(
            dict[
                'foo' =>
                    vec[dict['start' => '2016-04-19', 'end' => '2017-04-19']],
            ],
            dict['foo.*.start' => vec['before:foo.*.end']],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' =>
                    vec[dict['start' => '2016-04-19', 'end' => '2017-04-19']],
            ],
            dict['foo.*.end' => vec['before:foo.*.start']],
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict[
                'foo' =>
                    vec[dict['start' => '2016-04-19', 'end' => '2017-04-19']],
            ],
            dict['foo.*.end' => vec['after:foo.*.start']],
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' =>
                    vec[dict['start' => '2016-04-19', 'end' => '2017-04-19']],
            ],
            dict['foo.*.start' => vec['after:foo.*.end']],
        );
        self::assertTrue($v->fails());
    }

    public function testMultiplePassesCalls(): void {
        $v = self::validator(vec[], dict['foo' => 'string|required']);
        self::assertFalse($v->passes());
        self::assertFalse($v->passes());
    }

    public function testValidateWithValidAscii(): void {
        $v = self::validator(
            dict['foo' => 'Dusseldorf'],
            dict['foo' => 'ascii'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateWithInvalidAscii(): void {
        $v = self::validator(
            dict['foo' => 'Düsseldorf'],
            dict['foo' => 'ascii'],
        );
        self::assertFalse($v->passes());
    }

    public function testValidateWithValidUlid(): void {
        $v = self::validator(
            dict['foo' => '01gd6r360bp37zj17nxb55yv40'],
            dict['foo' => 'ulid'],
        );
        self::assertTrue($v->passes());
    }

    public function testValidateWithInvalidUlid(): void {
        $v = self::validator(
            dict['foo' => '01gd6r36-bp37z-17nx-55yv40'],
            dict['foo' => 'ulid'],
        );
        self::assertFalse($v->passes());
    }

    public function testNestedErrorMessagesAreRetrievedFromLocalArray(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'users' => vec[dict[
                    'name' => 'Taylor Otwell',
                    'posts' => vec[dict['name' => '']],
                ]],
            ],
            dict[
                'users.*.name' => vec['required'],
                'users.*.posts.*.name' => vec['required'],
            ],
            $trans,
            dict[
                'users.*.name.required' => 'user name is required',
                'users.*.posts.*.name.required' => 'post name is required',
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame('post name is required', $v->errors()->all()[0]);
    }

    public function testNestedArrayErrorMessagesAreRetrievedFromLocalArray(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'users' => vec[dict[
                    'name' => 'Taylor Otwell',
                    'posts' => vec[dict['name' => '']],
                ]],
            ],
            dict[
                'users.*.name' => vec['required'],
                'users.*.posts.*.name' => vec['required'],
            ],
            $trans,
            dict[
                'users.*.name' => dict['required' => 'user name is required'],
                'users.*.posts.*.name' =>
                    dict['required' => 'post name is required'],
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame('post name is required', $v->errors()->all()[0]);
    }

    public function testWildcardArrayCustomMessagesHandleMissingRulesGracefullyWhenAnotherRuleFails(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['users' => vec[dict['name' => 'Taylor']]],
            dict['users.*.name' => vec['required', 'in:Otwell']],
            $trans,
            dict['users.*.name' => dict['required' => 'user name is required']],
        );
        self::assertFalse($v->passes());
        self::assertSame('validation.in', $v->errors()->all()[0]);
    }

    public function testValidateDoesntThrowOnPass(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'required'],
            $trans,
        );
        self::assertSame(dict['foo' => 'bar'], $v->validate());
    }

    public function testValidatedDoesntThrowOnPass(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['foo' => 'required'],
            $trans,
        );
        self::assertSame(dict['foo' => 'bar'], $v->validated());
        $v = self::validator(dict[], dict[], $trans);
        self::assertSame(dict[], $v->validated());
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'qux'],
            dict['foo' => 'required', 'baz' => 'required'],
            $trans,
        );
        self::assertSame(dict['foo' => 'bar', 'baz' => 'qux'], $v->validated());
    }

    public function testHasFailedValidationRules(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Same:baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertEquals(
            dict['foo' => dict['Same' => vec['baz']]],
            $v->failed(),
        );
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'bar'],
            dict['foo' => 'Same:baz', 'baz' => 'Required'],
            $trans,
        );
        self::assertTrue($v->passes());
        self::assertEmpty($v->failed());
    }

    public function testFailingOnce(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Bail|Same:baz|In:qux'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertEquals(
            dict['foo' => dict['Same' => vec['baz']]],
            $v->failed(),
        );
    }

    public function testValidateUsingNestedValidationRulesPasses(): void {
        $rules = dict[
            'items' => vec['array'],
            'items.*' => vec['array', vec['required_array_keys', '|name']],
            'items.*.|name' => vec[vec['in', '|ABC123']],
        ];
        $data = dict['items' => vec[dict['|name' => '|ABC123']]];
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator($data, $rules, $trans);
        self::assertTrue($v->passes());
        $data = dict['items' => vec[dict['|name' => '|1234']]];
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator($data, $rules, $trans);
        self::assertSame(
            'validation.in',
            $v->messages()
                ->first('items.0.|name'),
        );
    }

    public function testNullable(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'x' => null,
                'y' => null,
                'z' => null,
                'a' => null,
                'b' => null,
            ],
            dict[
                'x' => 'string|nullable',
                'y' => 'integer|nullable',
                'z' => 'numeric|nullable',
                'a' => 'array|nullable',
                'b' => 'bool|nullable',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'x' => null,
                'y' => null,
                'z' => null,
                'a' => null,
                'b' => null,
            ],
            dict[
                'x' => 'string',
                'y' => 'integer',
                'z' => 'numeric',
                'a' => 'array',
                'b' => 'bool',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame('validation.string', $v->messages()->first('x'));
        self::assertSame('validation.integer', $v->messages()->first('y'));
        self::assertSame('validation.numeric', $v->messages()->first('z'));
        self::assertSame('validation.array', $v->messages()->first('a'));
        self::assertSame('validation.boolean', $v->messages()->first('b'));
    }

    public function testArrayNullableWithUnvalidatedArrayKeys(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => null],
            dict['x' => 'array|nullable', 'x.key' => 'string'],
            $trans,
        );
        self::assertTrue($v->passes());
        self::assertArrayHasKey('x', $v->validated());
        $v = self::validator(
            dict['x' => null],
            dict['x' => 'array', 'x.key' => 'string'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testNullableMakesNoDifferenceIfImplicitRuleExists(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => null, 'y' => null],
            dict[
                'x' => 'nullable|required_with:y|integer',
                'y' => 'nullable|required_with:x|integer',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => 'value', 'y' => null],
            dict[
                'x' => 'nullable|required_with:y|integer',
                'y' => 'nullable|required_with:x|integer',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame('validation.integer', $v->messages()->first('x'));
        $v = self::validator(
            dict['x' => 123, 'y' => null],
            dict[
                'x' => 'nullable|required_with:y|integer',
                'y' => 'nullable|required_with:x|integer',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'validation.required_with',
            $v->messages()
                ->first('y'),
        );
    }

    public function testProperLanguageLineIsSet(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.required' => 'required!'], 'en');
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('required!', $v->messages()->first('name'));
    }

    public function testAttributeNamesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('name is required!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required' => ':attribute is required!',
                'validation.attributes.name' => 'Name',
            ],
            'en',
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('Name is required!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $customAttributes = dict['name' => 'Name'];
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        $v->addCustomAttributes($customAttributes);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('Name is required!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        $v->setAttributeNames(dict['name' => 'Name']);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('Name is required!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':Attribute is required!'],
            'en',
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('Name is required!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':ATTRIBUTE is required!'],
            'en',
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('NAME is required!', $v->messages()->first('name'));
    }

    public function testAttributeNamesAreReplacedInArrays(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $v = self::validator(
            dict[
                'users' => vec[
                    dict['country_code' => 'US'],
                    dict['country_code' => null],
                ],
            ],
            dict['users.*.country_code' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'users.1.country_code is required!',
            $v->messages()->first('users.1.country_code'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.string' => ':attribute must be a string!',
                'validation.attributes.name.*' => 'Any name',
            ],
            'en',
        );
        $v = self::validator(
            dict['name' => vec['Jon', 2]],
            dict['name.*' => 'string'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Any name must be a string!',
            $v->messages()->first('name.1'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.string' => ':attribute must be a string!'],
            'en',
        );
        $v = self::validator(
            dict['name' => vec['Jon', 2]],
            dict['name.*' => 'string'],
            $trans,
        );
        $v->setAttributeNames(dict['name.*' => 'Any name']);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Any name must be a string!',
            $v->messages()->first('name.1'),
        );
        $v = self::validator(
            dict['users' => vec[dict['name' => 'Jon'], dict['name' => 2]]],
            dict['users.*.name' => 'string'],
            $trans,
        );
        $v->setAttributeNames(dict['users.*.name' => 'Any name']);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Any name must be a string!',
            $v->messages()->first('users.1.name'),
        );
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $v = self::validator(
            dict['title' => dict['nl' => '', 'en' => 'Hello']],
            dict['title.*' => 'required'],
            $trans,
            dict[],
            dict['title.nl' => 'Titel', 'title.en' => 'Title'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Titel is required!',
            $v->messages()->first('title.nl'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes' => dict['names.*' => 'names']],
            'en',
        );
        $v = self::validator(
            dict['names' => vec[null, 'name']],
            dict['names.*' => 'Required'],
            $trans,
        );
        $v->messages()->setFormat(':message');
        self::assertSame(
            'names is required!',
            $v->messages()->first('names.0'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes' => dict['names.*' => 'names']],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes' => dict['names.0' => 'First name']],
            'en',
        );
        $v = self::validator(
            dict['names' => vec[null, 'name']],
            dict['names.*' => 'Required'],
            $trans,
        );
        $v->messages()->setFormat(':message');
        self::assertSame(
            'First name is required!',
            $v->messages()->first('names.0'),
        );
    }

    public function testTranslatedAttributesCanBeMissing(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.gt.numeric' =>
                    ':attribute must be greater than :value.',
            ],
            'en',
        );
        $trans->addLines(dict['validation.attributes' => dict[]], 'en');
        $v = self::validator(
            dict['total' => 0],
            dict['total' => 'gt:0'],
            $trans,
        );
        self::assertSame(
            'total must be greater than 0.',
            $v->messages()->first('total'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.gt.numeric' =>
                    ':attribute must be greater than :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['total' => 0],
            dict['total' => 'gt:0'],
            $trans,
        );
        self::assertSame(
            'total must be greater than 0.',
            $v->messages()->first('total'),
        );
    }

    public function testCapitalizedDisplayableValuesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :Other is :Value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when Bar is Aaa.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :OTHER is :VALUE.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when BAR is AAA.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aAa'],
            dict['foo' => 'accepted_if:bar,aAa'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be accepted when bar is aAa.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.in_array' =>
                    'The value of :attribute does not exist in :Other.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => vec[1, 2, 3], 'bar' => vec[1, 2]],
            dict['foo.*' => 'in_array:bar.*'],
            $trans,
        );
        self::assertSame(
            'The value of foo.2 does not exist in Bar.*.',
            $v->messages()->first('foo.2'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.in_array' =>
                    'The value of :attribute does not exist in :OTHER.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => vec[1, 2, 3], 'bar' => vec[1, 2]],
            dict['foo.*' => 'in_array:bar.*'],
            $trans,
        );
        self::assertSame(
            'The value of foo.2 does not exist in BAR.*.',
            $v->messages()->first('foo.2'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.missing_with' =>
                    'The :attribute field must be missing when :Values is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => dict[], 'bar' => '2'],
            dict['foo' => 'missing_with:baz,bar'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be missing when Baz / Bar is present.',
            $v->errors()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.missing_with' =>
                    'The :attribute field must be missing when :VALUES is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => dict[], 'bar' => '2'],
            dict['foo' => 'missing_with:baz,bar'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be missing when BAZ / BAR is present.',
            $v->errors()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_with' =>
                    'The :attribute field must be present when :Values is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['bar' => 2, 'baz' => 2],
            dict['foo' => 'present_with:bar,baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present when Bar / Baz is present.',
            $v->errors()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_with' =>
                    'The :attribute field must be present when :VALUES is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['bar' => 2, 'baz' => 2],
            dict['foo' => 'present_with:bar,baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present when BAR / BAZ is present.',
            $v->errors()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibits' =>
                    'The :attribute field prohibits :Other being present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['email' => 'foo', 'emails' => 'bar', 'email_address' => 'baz'],
            dict['email' => 'prohibits:emails,email_address'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The email field prohibits Emails / Email address being present.',
            $v->messages()->first('email'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibits' =>
                    'The :attribute field prohibits :OTHER being present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['email' => 'foo', 'emails' => 'bar', 'email_address' => 'baz'],
            dict['email' => 'prohibits:emails,email_address'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The email field prohibits EMAILS / EMAIL ADDRESS being present.',
            $v->messages()->first('email'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if_accepted' =>
                    'The :attribute field is required when :Other is accepted.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => ''],
            dict['bar' => 'required_if_accepted:foo'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The bar field is required when Foo is accepted.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if_accepted' =>
                    'The :attribute field is required when :OTHER is accepted.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => ''],
            dict['bar' => 'required_if_accepted:foo'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The bar field is required when FOO is accepted.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_unless' =>
                    'The :attribute field is required unless :Other is in :Values.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'dayle', 'last' => ''],
            dict['last' => 'RequiredUnless:first,taylor,sven'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required unless First is in Taylor, Sven.',
            $v->messages()->first('last'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_unless' =>
                    'The :attribute field is required unless :OTHER is in :VALUES.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'dayle', 'last' => ''],
            dict['last' => 'RequiredUnless:first,taylor,sven'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required unless FIRST is in TAYLOR, SVEN.',
            $v->messages()->first('last'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_unless' =>
                    'The :attribute field is required unless :other is in :values.',
            ],
            'en',
        );
        $v = self::validator(
            dict['firstName' => 'dAyle', 'lastName' => ''],
            dict['lastName' => 'RequiredUnless:firstName,tAylor,sVen'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last name field is required unless first name is in tAylor, sVen.',
            $v->messages()->first('lastName'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_with' =>
                    'The :attribute field is required when :Values is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'Taylor', 'last' => ''],
            dict['last' => 'required_with:first'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required when First is present.',
            $v->messages()->first('last'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_with' =>
                    'The :attribute field is required when :VALUES is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'Taylor', 'last' => ''],
            dict['last' => 'required_with:first'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required when FIRST is present.',
            $v->messages()->first('last'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.same' => 'The :attribute field must match :Other.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Same:baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must match Baz.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.same' => 'The :attribute field must match :OTHER.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Same:baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must match BAZ.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.starts_with' =>
                    'The :attribute must start with one of the following values :Values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'starts_with:http,https'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must start with one of the following values Http, Https',
            $v->messages()->first('url'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.starts_with' =>
                    'The :attribute must start with one of the following values :VALUES',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'starts_with:http,https'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must start with one of the following values HTTP, HTTPS',
            $v->messages()->first('url'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.starts_with' =>
                    'The :attribute must start with one of the following values :values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'starts_with:hTtp,hTtps'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must start with one of the following values hTtp, hTtps',
            $v->messages()->first('url'),
        );
    }

    public function testIndexValuesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :index is required.'],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 0 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => ':Attribute :index is required.'],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 0 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' =>
                    vec[dict['name' => '', 'attributes' => vec['foo', 1]]],
            ],
            dict['input.*.attributes.*' => 'string'],
            $trans,
            dict[
                'input.*.attributes.*.string' =>
                    'Attribute (:first-index, :first-position) (:second-index, :second-position) must be a string.',
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Attribute (0, 1) (1, 2) must be a string.',
            $v->messages()->first('input.*.attributes.*'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :index is required.'],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 1 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => ':Attribute :index is required.'],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 1 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => 'Bob'], dict['name' => 'Jane']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :index is required.'],
        );
        self::assertTrue($v->passes());
    }

    public function testPositionValuesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :position is required.'],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 1 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' => ':Attribute :position is required.',
            ],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 1 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :position is required.'],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 2 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' => ':Attribute :position is required.',
            ],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            'Name 2 is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => 'Bob'], dict['name' => 'Jane']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict['input.*.name.required' => 'Name :position is required.'],
        );
        self::assertTrue($v->passes());
    }

    public function testOrdinalPositionValuesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' =>
                    'The :ordinal-position Name is required.',
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The 1st Name is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => '']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' =>
                    ':ordinal-position :Attribute is required.',
            ],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            '1st Name is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' =>
                    'The :ordinal-position Name is required.',
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The 2nd Name is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict[
                'input' => vec[
                    dict['name' => 'Bob'],
                    dict['name' => ''],
                    dict['name' => 'Jane'],
                ],
            ],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' =>
                    ':ordinal-position :Attribute is required.',
            ],
        );
        $v->setAttributeNames(dict['input.*.name' => 'name']);
        self::assertFalse($v->passes());
        self::assertSame(
            '2nd Name is required.',
            $v->messages()->first('input.*.name'),
        );
        $v = self::validator(
            dict['input' => vec[dict['name' => 'Bob'], dict['name' => 'Jane']]],
            dict['input.*.name' => 'required'],
            $trans,
            dict[
                'input.*.name.required' =>
                    'Name :ordinal-position is required.',
            ],
        );
        self::assertTrue($v->passes());
    }

    public function testCustomValidationLinesAreRespected(): void {
        $trans = self::getIlluminateArrayTranslator();
        ($trans->getLoader() as ArrayLoader)->addMessages(
            'en',
            'validation',
            dict[
                'required' => 'required!',
                'custom' =>
                    dict['name' => dict['required' => 'really required!']],
            ],
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('really required!', $v->messages()->first('name'));
    }

    public function testCustomValidationLinesAreRespectedWithAsterisks(): void {
        $trans = self::getIlluminateArrayTranslator();
        ($trans->getLoader() as ArrayLoader)->addMessages(
            'en',
            'validation',
            dict[
                'required' => 'required!',
                'custom' => dict[
                    'name.*' => dict['required' => 'all are really required!'],
                    'lang.en' => dict['required' => 'english is required!'],
                ],
            ],
        );
        $v = self::validator(
            dict['name' => vec['', ''], 'lang' => dict['en' => '']],
            dict[
                'name.*' => 'required|max:255',
                'lang.*' => 'required|max:255',
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'all are really required!',
            $v->messages()->first('name.0'),
        );
        self::assertSame(
            'all are really required!',
            $v->messages()->first('name.1'),
        );
        self::assertSame(
            'english is required!',
            $v->messages()->first('lang.en'),
        );
    }

    public function testValidationDotCustomDotAnythingCanBeTranslated(): void {
        $trans = self::getIlluminateArrayTranslator();
        ($trans->getLoader() as ArrayLoader)->addMessages(
            'en',
            'validation',
            dict[
                'required' => 'required!',
                'custom' => dict[
                    'validation' => dict[
                        'custom.*' => dict['integer' => 'should be integer!'],
                    ],
                ],
            ],
        );
        $v = self::validator(
            dict['validation' => dict['custom' => vec['string', 'string']]],
            dict['validation.custom.*' => 'integer'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'should be integer!',
            $v->messages()->first('validation.custom.0'),
        );
        self::assertSame(
            'should be integer!',
            $v->messages()->first('validation.custom.1'),
        );
    }

    public function testInlineValidationMessagesAreRespected(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
            dict['name.required' => 'require it please!'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('require it please!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
            dict['required' => 'require it please!'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('require it please!', $v->messages()->first('name'));
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['name' => 'foobarba'],
            dict['name' => 'size:9'],
            $trans,
            dict[
                'size' =>
                    dict['string' => ':attribute should be of length :size'],
            ],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'name should be of length 9',
            $v->messages()->first('name'),
        );
    }

    public function testInlineValidationMessagesAreRespectedWithAsterisks(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['name' => vec['', '']],
            dict['name.*' => 'required|max:255'],
            $trans,
            dict['name.*.required' => 'all must be required!'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'all must be required!',
            $v->messages()->first('name.0'),
        );
        self::assertSame(
            'all must be required!',
            $v->messages()->first('name.1'),
        );
    }

    public function testValidateArrayKeys(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rules = dict['user' => 'array:name,username'];
        $v = self::validator(
            dict['user' => dict['name' => 'Duilio', 'username' => 'duilio']],
            $rules,
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['user' => dict['name' => 'Duilio']],
            $rules,
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'user' => dict[
                    'name' => 'Duilio',
                    'username' => 'duilio',
                    'is_admin' => true,
                ],
            ],
            $rules,
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidationStopsAtFailedPresenceCheck(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['name' => null],
            dict['name' => 'Required|string'],
            $trans,
        );
        $v->passes();
        self::assertEquals(
            vec['validation.required'],
            $v->errors()->get('name'),
        );
        $v = self::validator(
            dict['name' => null, 'email' => 'email'],
            dict['name' => 'required_with:email|string'],
            $trans,
        );
        $v->passes();
        self::assertEquals(
            vec['validation.required_with'],
            $v->errors()->get('name'),
        );
        $v = self::validator(
            dict['name' => null, 'email' => ''],
            dict['name' => 'required_with:email|string'],
            $trans,
        );
        $v->passes();
        self::assertEquals(vec['validation.string'], $v->errors()->get('name'));
        $v = self::validator(dict[], dict['name' => 'present|string'], $trans);
        $v->passes();
        self::assertEquals(
            vec['validation.present'],
            $v->errors()->get('name'),
        );
    }

    public function testValidatePresentIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_if' =>
                    'The :attribute field must be present when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['bar' => 1],
            dict['foo' => 'present_if:bar,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present when bar is 1.',
            $v->errors()->first('foo'),
        );
        $v = self::validator(
            dict['bar' => 1, 'foo' => null],
            dict['foo' => 'present_if:bar,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 1, 'foo' => ''],
            dict['foo' => 'present_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 1, 'foo' => vec[dict['name' => 'a']]],
            dict['foo.*.id' => 'present_if:bar,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo.0.id field must be present when bar is 1.',
            $v->errors()->first('foo.0.id'),
        );
        $v = self::validator(
            dict['bar' => 1, 'foo' => vec[dict['id' => '', 'name' => 'a']]],
            dict['foo.*.id' => 'present_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 1, 'foo' => vec[dict['id' => null, 'name' => 'a']]],
            dict['foo.*.id' => 'present_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 1, 'foo' => '2'],
            dict['foo' => 'present_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2],
            dict['foo' => 'present_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidatePresentUnless(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_unless' =>
                    'The :attribute field must be present unless :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['bar' => 2],
            dict['foo' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present unless bar is 1.',
            $v->errors()->first('foo'),
        );
        $v = self::validator(
            dict['bar' => 2, 'foo' => null],
            dict['foo' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2, 'foo' => ''],
            dict['foo' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2, 'foo' => vec[dict['name' => 'a']]],
            dict['foo.*.id' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo.0.id field must be present unless bar is 1.',
            $v->errors()->first('foo.0.id'),
        );
        $v = self::validator(
            dict['bar' => 2, 'foo' => vec[dict['id' => '', 'name' => 'a']]],
            dict['foo.*.id' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2, 'foo' => vec[dict['id' => null, 'name' => 'a']]],
            dict['foo.*.id' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2, 'foo' => '2'],
            dict['foo' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 1],
            dict['foo' => 'present_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidatePresentWith(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_with' =>
                    'The :attribute field must be present when :values is present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 1, 'bar' => 2],
            dict['foo' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => null, 'bar' => 2],
            dict['foo' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '', 'bar' => 2],
            dict['foo' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['name' => 'a']], 'bar' => 2],
            dict['foo.*.id' => 'present_with:bar'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo.0.id field must be present when bar is present.',
            $v->errors()->first('foo.0.id'),
        );
        $v = self::validator(
            dict['foo' => vec[dict['id' => '']], 'bar' => 2],
            dict['foo.*.id' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => null]], 'bar' => 2],
            dict['foo.*.id' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 1],
            dict['foo' => 'present_with:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2],
            dict['foo' => 'present_with:bar'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present when bar is present.',
            $v->errors()->first('foo'),
        );
    }

    public function testValidatePresentWithAll(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.present_with_all' =>
                    'The :attribute field must be present when :values are present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 1, 'bar' => 2, 'baz' => 1],
            dict['foo' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => null, 'bar' => 2, 'baz' => 1],
            dict['foo' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '', 'bar' => 2, 'baz' => 1],
            dict['foo' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['name' => 'a']], 'bar' => 2, 'baz' => 1],
            dict['foo.*.id' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo.0.id field must be present when bar / baz are present.',
            $v->errors()->first('foo.0.id'),
        );
        $v = self::validator(
            dict['foo' => vec[dict['id' => '']], 'bar' => 2, 'baz' => 1],
            dict['foo.*.id' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['id' => null]], 'bar' => 2, 'baz' => 1],
            dict['foo.*.id' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 1, 'bar' => 2],
            dict['foo' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['bar' => 2, 'baz' => 1],
            dict['foo' => 'present_with_all:bar,baz'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must be present when bar / baz are present.',
            $v->errors()->first('foo'),
        );
    }

    public function testRequiredWithoutMultiple(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rules = dict[
            'f1' => 'required_without:f2,f3',
            'f2' => 'required_without:f1,f3',
            'f3' => 'required_without:f1,f2',
        ];
        $v = self::validator(dict[], $rules, $trans);
        self::assertTrue($v->fails());
        $v = self::validator(dict['f1' => 'foo'], $rules, $trans);
        self::assertTrue($v->fails());
        $v = self::validator(dict['f2' => 'foo'], $rules, $trans);
        self::assertTrue($v->fails());
        $v = self::validator(dict['f3' => 'foo'], $rules, $trans);
        self::assertTrue($v->fails());
        $v =
            self::validator(dict['f1' => 'foo', 'f2' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['f1' => 'foo', 'f3' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['f2' => 'foo', 'f3' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['f1' => 'foo', 'f2' => 'bar', 'f3' => 'baz'],
            $rules,
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testRequiredWithoutAll(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rules = dict[
            'f1' => 'required_without_all:f2,f3',
            'f2' => 'required_without_all:f1,f3',
            'f3' => 'required_without_all:f1,f2',
        ];
        $v = self::validator(dict[], $rules, $trans);
        self::assertTrue($v->fails());
        $v = self::validator(dict['f1' => 'foo'], $rules, $trans);
        self::assertTrue($v->passes());
        $v = self::validator(dict['f2' => 'foo'], $rules, $trans);
        self::assertTrue($v->passes());
        $v = self::validator(dict['f3' => 'foo'], $rules, $trans);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['f1' => 'foo', 'f2' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['f1' => 'foo', 'f3' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v =
            self::validator(dict['f2' => 'foo', 'f3' => 'bar'], $rules, $trans);
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['f1' => 'foo', 'f2' => 'bar', 'f3' => 'baz'],
            $rules,
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testRequiredIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor'],
            dict['last' => 'required_if:first,taylor'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'required_if:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'required_if:first,taylor,dayle'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'dayle', 'last' => 'rees'],
            dict['last' => 'required_if:first,taylor,dayle'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true],
            dict['bar' => 'required_if:foo,false'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true],
            dict['bar' => 'required_if:foo,null'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 0],
            dict['bar' => 'required_if:foo,0'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '0'],
            dict['bar' => 'required_if:foo,0'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 1],
            dict['bar' => 'required_if:foo,1'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '1'],
            dict['bar' => 'required_if:foo,1'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true],
            dict['bar' => 'required_if:foo,true'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false],
            dict['bar' => 'required_if:foo,false'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'dayle', 'last' => ''],
            dict['last' => 'RequiredIf:first,taylor,dayle'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required when first is dayle.',
            $v->messages()->first('last'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 0],
            dict[
                'foo' => 'nullable|required|boolean',
                'bar' => 'required_if:foo,true',
                'baz' => 'required_if:foo,false',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertCount(1, $v->messages());
        self::assertSame(
            'The baz field is required when foo is 0.',
            $v->messages()->first('baz'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[],
            dict[
                'foo' => 'nullable|boolean',
                'baz' => 'nullable|required_if:foo,false',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => null],
            dict[
                'foo' => 'nullable|boolean',
                'baz' => 'nullable|required_if:foo,false',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[],
            dict[
                'foo' => 'nullable|boolean',
                'baz' => 'nullable|required_if:foo,null',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => null],
            dict[
                'foo' => 'nullable|boolean',
                'baz' => 'nullable|required_if:foo,null',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertCount(1, $v->messages());
        self::assertSame(
            'The baz field is required when foo is empty.',
            $v->messages()->first('baz'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'bar', 'customfield' => dict['1' => 'taylor']],
            dict[
                'customfield' => vec['nullable', 'array'],
                'foo' => 'required_if:customfield.1,taylor',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testRequiredUnless(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'sven'],
            dict['last' => 'required_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor'],
            dict['last' => 'required_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'sven', 'last' => 'wittevrongel'],
            dict['last' => 'required_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor'],
            dict['last' => 'required_unless:first,taylor,sven'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'sven'],
            dict['last' => 'required_unless:first,taylor,sven'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false],
            dict['bar' => 'required_unless:foo,false'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false],
            dict['bar' => 'required_unless:foo,true'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['bar' => '1'],
            dict['bar' => 'required_unless:foo,true'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[],
            dict['bar' => 'required_unless:foo,true'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[],
            dict['bar' => 'required_unless:foo,null'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true],
            dict['bar' => 'required_unless:foo,null'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '0'],
            dict['bar' => 'required_unless:foo,0'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 0],
            dict['bar' => 'required_unless:foo,0'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '1'],
            dict['bar' => 'required_unless:foo,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 1],
            dict['bar' => 'required_unless:foo,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_unless' =>
                    'The :attribute field is required unless :other is in :values.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'dayle', 'last' => ''],
            dict['last' => 'RequiredUnless:first,taylor,sven'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is required unless first is in taylor, sven.',
            $v->messages()->first('last'),
        );
    }

    public function testProhibitedIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'prohibited_if:first,taylor'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor'],
            dict['last' => 'prohibited_if:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'prohibited_if:first,taylor,jess'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor'],
            dict['last' => 'prohibited_if:first,taylor,jess'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true, 'bar' => 'baz'],
            dict['bar' => 'prohibited_if:foo,false'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true, 'bar' => 'baz'],
            dict['bar' => 'prohibited_if:foo,true'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibited_if' =>
                    'The :attribute field is prohibited when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'jess', 'last' => 'archer'],
            dict['last' => 'prohibited_if:first,taylor,jess'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is prohibited when first is jess.',
            $v->messages()->first('last'),
        );
    }

    public function testValidateProhibitedAcceptedIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'baz'],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'on', 'bar' => ''],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '1', 'bar' => false],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 1, 'bar' => null],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'true', 'bar' => vec['baz']],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => true],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibited_if_accepted' =>
                    'The :attribute field is prohibited when :other is accepted.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'true', 'bar' => 'baz'],
            dict['bar' => 'prohibited_if_accepted:foo'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The bar field is prohibited when foo is accepted.',
            $v->messages()->first('bar'),
        );
    }

    public function testValidateProhibitedDeclinedIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'baz'],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'off', 'bar' => ''],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => '0', 'bar' => false],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 0, 'bar' => null],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'false', 'bar' => vec['baz']],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibited_if_declined' =>
                    'The :attribute field is prohibited when :other is declined.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'false', 'bar' => 'baz'],
            dict['bar' => 'prohibited_if_declined:foo'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The bar field is prohibited when foo is declined.',
            $v->messages()->first('bar'),
        );
    }

    public function testProhibitedUnless(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'jess', 'last' => 'archer'],
            dict['last' => 'prohibited_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'prohibited_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'jess'],
            dict['last' => 'prohibited_unless:first,taylor'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'taylor', 'last' => 'otwell'],
            dict['last' => 'prohibited_unless:first,taylor,jess'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['first' => 'jess', 'last' => 'archer'],
            dict['last' => 'prohibited_unless:first,taylor,jess'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false, 'bar' => 'baz'],
            dict['bar' => 'prohibited_unless:foo,false'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => false, 'bar' => 'baz'],
            dict['bar' => 'prohibited_unless:foo,true'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibited_unless' =>
                    'The :attribute field is prohibited unless :other is in :values.',
            ],
            'en',
        );
        $v = self::validator(
            dict['first' => 'tim', 'last' => 'macdonald'],
            dict['last' => 'prohibitedUnless:first,taylor,jess'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The last field is prohibited unless first is in taylor, jess.',
            $v->messages()->first('last'),
        );
    }

    public function testProhibits(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => vec['foo']],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => dict[]],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => ''],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => null],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => false],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'emails' => vec['foo']],
            dict['email' => 'prohibits:email_address,emails'],
            $trans,
        );
        self::assertTrue($v->fails());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo'],
            dict['email' => 'prohibits:emails'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['email' => 'foo', 'other' => 'foo'],
            dict['email' => 'prohibits:email_address,emails'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.prohibits' =>
                    'The :attribute field prohibits :other being present.',
            ],
            'en',
        );
        $v = self::validator(
            dict['email' => 'foo', 'emails' => 'bar', 'email_address' => 'baz'],
            dict['email' => 'prohibits:emails,email_address'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The email field prohibits emails / email address being present.',
            $v->messages()->first('email'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['email' => 'foo', 'emails' => 'foo'],
                    dict['emails' => 'foo'],
                ],
            ],
            dict['foo.*.email' => 'prohibits:foo.*.emails'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.email'));
        self::assertFalse($v->messages()->has('foo.1.email'));
    }

    public function testLowercase(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'lower' => 'lowercase',
                'mixed' => 'MixedCase',
                'upper' => 'UPPERCASE',
                'lower_multibyte' => 'carácter multibyte',
                'mixed_multibyte' => 'carÁcter multibyte',
                'upper_multibyte' => 'CARÁCTER MULTIBYTE',
            ],
            dict[
                'lower' => 'lowercase',
                'mixed' => 'lowercase',
                'upper' => 'lowercase',
                'lower_multibyte' => 'lowercase',
                'mixed_multibyte' => 'lowercase',
                'upper_multibyte' => 'lowercase',
            ],
            $trans,
        );
        self::assertSame(
            vec['mixed', 'upper', 'mixed_multibyte', 'upper_multibyte'],
            $v->messages()->keys(),
        );
    }

    public function testUppercase(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'lower' => 'lowercase',
                'mixed' => 'MixedCase',
                'upper' => 'UPPERCASE',
                'lower_multibyte' => 'carácter multibyte',
                'mixed_multibyte' => 'carÁcter multibyte',
                'upper_multibyte' => 'CARÁCTER MULTIBYTE',
            ],
            dict[
                'lower' => 'uppercase',
                'mixed' => 'uppercase',
                'upper' => 'uppercase',
                'lower_multibyte' => 'uppercase',
                'mixed_multibyte' => 'uppercase',
                'upper_multibyte' => 'uppercase',
            ],
            $trans,
        );
        self::assertSame(
            vec['lower', 'mixed', 'lower_multibyte', 'mixed_multibyte'],
            $v->messages()->keys(),
        );
    }

    public function testValidateAcceptedIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'off', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => null, 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 0, 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '0', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => false, 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'false', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'on', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '1', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 1, 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => true, 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'true', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aaa'],
            dict['foo' => 'accepted_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when bar is aaa.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'abc'],
            dict['foo' => 'accepted_if:bar,aaa,bbb,abc'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when bar is abc.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => false],
            dict['foo' => 'accepted_if:bar,false'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when bar is false.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.accepted_if' =>
                    'The :attribute field must be accepted when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'no', 'bar' => true],
            dict['foo' => 'accepted_if:bar,true'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be accepted when bar is true.',
            $v->messages()->first('foo'),
        );
    }

    public function testValidateDeclinedIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'on', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => null, 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 1, 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => '1', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => true, 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'true', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => 'no', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'off', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 0, 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '0', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => false, 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => 'false', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.declined_if' =>
                    'The :attribute field must be declined when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'aaa'],
            dict['foo' => 'declined_if:bar,aaa'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be declined when bar is aaa.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.declined_if' =>
                    'The :attribute field must be declined when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => 'abc'],
            dict['foo' => 'declined_if:bar,aaa,bbb,abc'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be declined when bar is abc.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.declined_if' =>
                    'The :attribute field must be declined when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => false],
            dict['foo' => 'declined_if:bar,false'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be declined when bar is false.',
            $v->messages()->first('foo'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.declined_if' =>
                    'The :attribute field must be declined when :other is :value.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => 'yes', 'bar' => true],
            dict['foo' => 'declined_if:bar,true'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The foo field must be declined when bar is true.',
            $v->messages()->first('foo'),
        );
    }

    public function testValidateEndsWith(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'ends_with:hello'],
            $trans,
        );
        self::assertFalse($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'ends_with:world'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'ends_with:world,hello'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.ends_with' =>
                    'The :attribute must end with one of the following values :values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'ends_with:http'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must end with one of the following values http',
            $v->messages()->first('url'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.ends_with' =>
                    'The :attribute must end with one of the following values :values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'ends_with:http,https'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must end with one of the following values http, https',
            $v->messages()->first('url'),
        );
    }

    public function testValidateStartsWith(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'starts_with:hello'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'starts_with:world'],
            $trans,
        );
        self::assertFalse($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => 'hello world'],
            dict['x' => 'starts_with:world,hello'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.starts_with' =>
                    'The :attribute must start with one of the following values :values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'starts_with:http'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must start with one of the following values http',
            $v->messages()->first('url'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.starts_with' =>
                    'The :attribute must start with one of the following values :values',
            ],
            'en',
        );
        $v = self::validator(
            dict['url' => 'laravel.com'],
            dict['url' => 'starts_with:http,https'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The url must start with one of the following values http, https',
            $v->messages()->first('url'),
        );
    }

    public function testValidateBase64DoesNotThrowOnNonStringValue(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => vec['array']],
            dict['x' => 'base64'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidateImplicitEachWithAsterisks(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict['foo' => vec[5, 10, 15]];
        $v = self::validator(
            $data,
            dict['foo' => 'Array', 'foo.*' => 'Numeric|Min:6|Max:16'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            $data,
            dict['foo' => 'Array', 'foo.*' => 'Numeric|Min:4|Max:16'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            $data,
            dict[
                'foo' => 'Array',
                'foo.*' => vec['Numeric', 'Min:6', 'Max:16'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            $data,
            dict[
                'foo' => 'Array',
                'foo.*' => vec['Numeric', 'Min:4', 'Max:16'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo' => 'Array', 'foo.*.name' => 'Required|String'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo' => 'Array', 'foo.*.name' => 'Required|Numeric'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'votes' => vec[1, 2]],
                    dict['name' => 'second', 'votes' => vec['something', 2]],
                ],
            ],
            dict[
                'foo' => 'Array',
                'foo.*.name' => 'Required|String',
                'foo.*.votes.*' => 'Required|Integer',
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo' => 'Array', 'foo.*.name' => vec['Required', 'String']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo' => 'Array', 'foo.*.name' => vec['Required', 'Numeric']],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'votes' => vec[1, 2]],
                    dict['name' => 'second', 'votes' => vec['something', 2]],
                ],
            ],
            dict[
                'foo' => 'Array',
                'foo.*.name' => vec['Required', 'String'],
                'foo.*.votes.*' => vec['Required', 'Integer'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testPlaceholdersAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'matrix' =>
                    dict['\\' => vec['invalid'], '1\\' => vec['invalid']],
            ],
            dict['matrix.*.*' => 'integer'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['matrix' => dict['\\' => vec[1], '1\\' => vec[1]]],
            dict['matrix.*.*' => 'integer'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => dict['bar' => 'valid'],
                'foo.bar' => 'invalid',
                'foo->bar' => 'valid',
            ],
            dict['foo\.bar' => 'required|in:valid'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertArrayHasKey('foo.bar', $v->errors()->getMessages());
        $v = self::validator(
            dict['foo.bar' => 'valid'],
            dict['foo\.bar' => 'required|in:valid'],
            $trans,
        );
        self::assertTrue($v->passes());
        self::assertArrayHasKey('foo.bar', $v->validated());
    }

    public function testImplicitEachWithAsterisksWithArrayValues(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => dict['bar.baz' => '']],
            dict['foo' => 'required'],
            $trans,
        );
        self::assertEquals(
            dict['foo' => dict['bar.baz' => '']],
            $v->validated(),
        );
    }

    public function testValidateNestedArrayWithCommonParentChildKey(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict[
            'products' => vec[
                dict['price' => 2, 'options' => vec[dict['price' => 1]]],
                dict['price' => 2, 'options' => vec[dict['price' => 0]]],
            ],
        ];
        $v = self::validator(
            $data,
            dict['products.*.price' => 'numeric|min:1'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidateNestedArrayWithNonNumericKeys(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict['item_amounts' => dict['item_123' => 2]];
        $v = self::validator(
            $data,
            dict['item_amounts.*' => 'numeric|min:5'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidateImplicitEachWithAsterisksConfirmed(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'password' => 'foo0',
                        'password_confirmation' => 'foo0',
                    ],
                    dict[
                        'password' => 'foo1',
                        'password_confirmation' => 'foo1',
                    ],
                ],
            ],
            dict['foo.*.password' => 'confirmed'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'bar' => vec[
                            dict[
                                'password' => 'bar0',
                                'password_confirmation' => 'bar0',
                            ],
                            dict[
                                'password' => 'bar1',
                                'password_confirmation' => 'bar1',
                            ],
                        ],
                    ],
                    dict[
                        'bar' => vec[
                            dict[
                                'password' => 'bar2',
                                'password_confirmation' => 'bar2',
                            ],
                            dict[
                                'password' => 'bar3',
                                'password_confirmation' => 'bar3',
                            ],
                        ],
                    ],
                ],
            ],
            dict['foo.*.bar.*.password' => 'confirmed'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'password' => 'foo0',
                        'password_confirmation' => 'bar0',
                    ],
                    dict['password' => 'foo1'],
                ],
            ],
            dict['foo.*.password' => 'confirmed'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.password'));
        self::assertTrue($v->messages()->has('foo.1.password'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['password' => 'bar0'],
                        dict[
                            'password' => 'bar1',
                            'password_confirmation' => 'bar2',
                        ],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.password' => 'confirmed'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.password'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.password'));
    }

    public function testValidateImplicitEachWithAsterisksDifferent(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'foo', 'last' => 'bar'],
                    dict['name' => 'bar', 'last' => 'foo'],
                ],
            ],
            dict['foo.*.name' => vec['different:foo.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => 'foo', 'last' => 'bar'],
                        dict['name' => 'bar', 'last' => 'foo'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['different:foo.*.bar.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'foo', 'last' => 'foo'],
                    dict['name' => 'bar', 'last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['different:foo.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => 'foo', 'last' => 'foo'],
                        dict['name' => 'bar', 'last' => 'bar'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['different:foo.*.bar.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksSame(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'foo', 'last' => 'foo'],
                    dict['name' => 'bar', 'last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['same:foo.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => 'foo', 'last' => 'foo'],
                        dict['name' => 'bar', 'last' => 'bar'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['same:foo.*.bar.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'foo', 'last' => 'bar'],
                    dict['name' => 'bar', 'last' => 'foo'],
                ],
            ],
            dict['foo.*.name' => vec['same:foo.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => 'foo', 'last' => 'bar'],
                        dict['name' => 'bar', 'last' => 'foo'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['same:foo.*.bar.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequired(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo.*.name' => vec['Required']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict['foo.*.name' => vec['Required']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null],
                    dict['name' => null, 'last' => 'last'],
                ],
            ],
            dict['foo.*.name' => vec['Required']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[dict['name' => null], dict['name' => null]],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['Required']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredIf(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'last' => 'foo'],
                    dict['last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['Required_if:foo.*.last,foo']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'last' => 'foo'],
                    dict['last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['Required_if:foo.*.last,foo']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'foo'],
                    dict['name' => null, 'last' => 'foo'],
                ],
            ],
            dict['foo.*.name' => vec['Required_if:foo.*.last,foo']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => null, 'last' => 'foo'],
                        dict['name' => null, 'last' => 'foo'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['Required_if:foo.*.bar.*.last,foo']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredIfAndEmptyKey(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['users' => dict['' => dict['role' => 'admin']]],
            dict[
                'users.*.invite_code' => vec['Required_if:users.*.role,admin'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('users..invite_code'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredUnless(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'foo'],
                    dict['name' => 'second', 'last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['Required_unless:foo.*.last,foo']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'foo'],
                    dict['name' => 'second', 'last' => 'foo'],
                ],
            ],
            dict[
                'foo.*.bar.*.name' =>
                    vec['Required_unless:foo.*.bar.*.last,foo'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'baz'],
                    dict['name' => null, 'last' => 'bar'],
                ],
            ],
            dict['foo.*.name' => vec['Required_unless:foo.*.last,foo']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => null, 'last' => 'bar'],
                        dict['name' => null, 'last' => 'bar'],
                    ],
                ]],
            ],
            dict[
                'foo.*.bar.*.name' =>
                    vec['Required_unless:foo.*.bar.*.last,foo'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredWith(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'last' => 'last'],
                    dict['name' => 'second', 'last' => 'last'],
                ],
            ],
            dict['foo.*.name' => vec['Required_with:foo.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'last' => 'last'],
                    dict['name' => 'second', 'last' => 'last'],
                ],
            ],
            dict['foo.*.name' => vec['Required_with:foo.*.last']],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'last'],
                    dict['name' => null, 'last' => 'last'],
                ],
            ],
            dict['foo.*.name' => vec['Required_with:foo.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'fields' => dict[
                    'fr' => dict['name' => '', 'content' => 'ragnar'],
                    'es' => dict['name' => '', 'content' => 'lagertha'],
                ],
            ],
            dict['fields.*.name' => 'required_with:fields.*.content'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => null, 'last' => 'last'],
                        dict['name' => null, 'last' => 'last'],
                    ],
                ]],
            ],
            dict['foo.*.bar.*.name' => vec['Required_with:foo.*.bar.*.last']],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredWithAll(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'name' => 'first',
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                    dict[
                        'name' => 'second',
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_with_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'name' => 'first',
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                    dict[
                        'name' => 'second',
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_with_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict[
                        'name' => null,
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                    dict[
                        'name' => null,
                        'last' => 'last',
                        'middle' => 'middle',
                    ],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_with_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict[
                            'name' => null,
                            'last' => 'last',
                            'middle' => 'middle',
                        ],
                        dict[
                            'name' => null,
                            'last' => 'last',
                            'middle' => 'middle',
                        ],
                    ],
                ]],
            ],
            dict[
                'foo.*.bar.*.name' => vec[
                    'Required_with_all:foo.*.bar.*.last,foo.*.bar.*.middle',
                ],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredWithout(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'middle' => 'middle'],
                    dict['name' => 'second', 'last' => 'last'],
                ],
            ],
            dict[
                'foo.*.name' => vec['Required_without:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first', 'middle' => 'middle'],
                    dict['name' => 'second', 'last' => 'last'],
                ],
            ],
            dict[
                'foo.*.name' => vec['Required_without:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'last' => 'last'],
                    dict['name' => null, 'middle' => 'middle'],
                ],
            ],
            dict[
                'foo.*.name' => vec['Required_without:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => null, 'last' => 'last'],
                        dict['name' => null, 'middle' => 'middle'],
                    ],
                ]],
            ],
            dict[
                'foo.*.bar.*.name' =>
                    vec['Required_without:foo.*.bar.*.last,foo.*.bar.*.middle'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testValidateImplicitEachWithAsterisksRequiredWithoutAll(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first'],
                    dict['name' => null, 'middle' => 'middle'],
                    dict[
                        'name' => null,
                        'middle' => 'middle',
                        'last' => 'last',
                    ],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_without_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => 'first'],
                    dict['name' => null, 'middle' => 'middle'],
                    dict[
                        'name' => null,
                        'middle' => 'middle',
                        'last' => 'last',
                    ],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_without_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['name' => null, 'foo' => 'foo', 'bar' => 'bar'],
                    dict['name' => null, 'foo' => 'foo', 'bar' => 'bar'],
                ],
            ],
            dict[
                'foo.*.name' =>
                    vec['Required_without_all:foo.*.last,foo.*.middle'],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.name'));
        self::assertTrue($v->messages()->has('foo.1.name'));
        $v = self::validator(
            dict[
                'foo' => vec[dict[
                    'bar' => vec[
                        dict['name' => null, 'foo' => 'foo', 'bar' => 'bar'],
                        dict['name' => null, 'foo' => 'foo', 'bar' => 'bar'],
                    ],
                ]],
            ],
            dict[
                'foo.*.bar.*.name' => vec[
                    'Required_without_all:foo.*.bar.*.last,foo.*.bar.*.middle',
                ],
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertTrue($v->messages()->has('foo.0.bar.0.name'));
        self::assertTrue($v->messages()->has('foo.0.bar.1.name'));
    }

    public function testInvalidMethod(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            vec[
                dict['name' => 'John'],
                dict['name' => null],
                dict['name' => ''],
            ],
            dict['*.name' => 'required'],
            $trans,
        );
        self::assertEquals(
            dict[1 => dict['name' => null], 2 => dict['name' => '']],
            $v->invalid(),
        );
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'required'],
            $trans,
        );
        self::assertEquals(dict['name' => ''], $v->invalid());
    }

    public function testValidMethod(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            vec[
                dict['name' => 'John'],
                dict['name' => null],
                dict['name' => ''],
                dict['name' => 'Doe'],
            ],
            dict['*.name' => 'required'],
            $trans,
        );
        self::assertEquals(
            dict[0 => dict['name' => 'John'], 3 => dict['name' => 'Doe']],
            $v->valid(),
        );
        $v = self::validator(
            dict['name' => 'Carlos', 'age' => 'unknown', 'gender' => 'male'],
            dict[
                'name' => 'required',
                'gender' => 'in:male,female',
                'age' => 'required|int',
            ],
            $trans,
        );
        self::assertEquals(
            dict['name' => 'Carlos', 'gender' => 'male'],
            $v->valid(),
        );
    }

    public function testNestedInvalidMethod(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'testvalid' => 'filled',
                'testinvalid' => '',
                'records' => vec['ABC123', 'ABC122', 'ABB132', 'ADCD23'],
            ],
            dict[
                'testvalid' => 'filled',
                'testinvalid' => 'filled',
                'records.*' => vec['required', 'regex:/[A-F]{3}[0-9]{3}/'],
            ],
            $trans,
        );
        self::assertEquals(
            dict['testinvalid' => '', 'records' => dict[3 => 'ADCD23']],
            $v->invalid(),
        );
    }

    public function testExcludeBeforeADependentRule(): void {
        $validator = self::validator(
            dict['profile_id' => null, 'type' => 'denied'],
            dict[
                'type' => vec['required', 'string', 'exclude'],
                'profile_id' =>
                    vec['nullable', 'required_if:type,profile', 'integer'],
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['profile_id' => null], $validator->validated());
        $validator = self::validator(
            dict['profile_id' => null, 'type' => 'profile'],
            dict[
                'type' => vec['required', 'string', 'exclude'],
                'profile_id' =>
                    vec['nullable', 'required_if:type,profile', 'integer'],
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertFalse($validator->passes());
        self::assertSame(
            dict['profile_id' => vec['validation.required_if']],
            $validator->getMessageBag()->getMessages(),
        );
    }

    public function testExcludeUnless(): void {
        $validator = self::validator(
            dict['cat' => 'Felix', 'mouse' => 'Jerry'],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_unless:cat,Tom|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['cat' => 'Felix'], $validator->validated());
        $validator = self::validator(
            dict['cat' => 'Felix'],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_unless:cat,Tom|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['cat' => 'Felix'], $validator->validated());
        $validator = self::validator(
            dict['cat' => 'Tom', 'mouse' => 'Jerry'],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_unless:cat,Tom|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['cat' => 'Tom', 'mouse' => 'Jerry'],
            $validator->validated(),
        );
        $validator = self::validator(
            dict['cat' => 'Tom'],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_unless:cat,Tom|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->fails());
        self::assertSame(
            dict['mouse' => vec['validation.required']],
            $validator->messages()->toArray(),
        );
        $validator = self::validator(
            dict['foo' => true, 'bar' => 'baz'],
            dict['foo' => 'nullable', 'bar' => 'exclude_unless:foo,null'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['foo' => true], $validator->validated());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['bar' => 'Hello'],
            dict['bar' => 'exclude_unless:foo,true'],
            $trans,
        );
        self::assertTrue($v->passes());
        self::assertSame(dict[], $v->validated());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['bar' => 'Hello'],
            dict['bar' => 'exclude_unless:foo,null'],
            $trans,
        );
        self::assertTrue($v->passes());
        self::assertSame(dict['bar' => 'Hello'], $v->validated());
    }

    public function testExcludeWithout(): void {
        $validator = self::validator(
            dict['region' => 'South'],
            dict[
                'country' =>
                    'exclude_without:region|nullable|required_with:region|string|min:3',
                'region' =>
                    'exclude_without:country|nullable|required_with:country|string|min:3',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->fails());
        self::assertSame(
            dict['country' => vec['validation.required_with']],
            $validator->messages()->toArray(),
        );
    }

    public function testExcludedAttributesDoNotExcludeAttributesSharingTheirName(
    ): void {
        $validator = self::validator(
            dict['price' => dict['amount' => 10], 'price_note' => 'On sale'],
            dict[
                'price' => 'exclude|array',
                'price.amount' => 'integer',
                'price_note' => 'string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['price_note' => 'On sale'],
            $validator->validated(),
        );
    }

    public function testValidateFailsWithAsterisksAsDataKeys(): void {
        $post = dict[
            'data' => dict[
                0 => dict['date' => '2019-01-24'],
                1 => dict['date' => 'blah'],
                '*' => dict['date' => 'blah'],
            ],
        ];
        $rules = dict['data.*.date' => 'required|date'];
        $validator = self::validator(
            $post,
            $rules,
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->fails());
        self::assertSame(
            dict[
                'data.1.date' => vec['validation.date'],
                'data.*.date' => vec['validation.date'],
            ],
            $validator->messages()->toArray(),
        );
    }

    public function testFailOnFirstError(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict['foo' => 'bar', 'age' => 30];
        $rules = dict[
            'foo' => vec['required', 'string'],
            'baz' => vec['required'],
            'age' => vec['required', 'min:31'],
        ];
        $expectedFailOnFirstErrorDisableResult = dict[
            'baz' => vec['validation.required'],
            'age' => vec['validation.min.string'],
        ];
        $failOnFirstErrorDisable = self::validator($data, $rules, $trans);
        self::assertFalse($failOnFirstErrorDisable->passes());
        self::assertEquals(
            $expectedFailOnFirstErrorDisableResult,
            $failOnFirstErrorDisable->getMessageBag()->getMessages(),
        );
        $expectedFailOnFirstErrorEnableResult =
            dict['baz' => vec['validation.required']];
        $failOnFirstErrorEnable =
            self::validator($data, $rules, $trans, dict[], dict[]);
        $failOnFirstErrorEnable->stopOnFirstFailure();
        self::assertFalse($failOnFirstErrorEnable->passes());
        self::assertEquals(
            $expectedFailOnFirstErrorEnableResult,
            $failOnFirstErrorEnable->getMessageBag()->getMessages(),
        );
    }

    public function testArrayKeysValidationPassedWhenHasKeys(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data =
            dict['baz' => dict['foo' => 'bar', 'fee' => 'faa', 'laa' => 'lee']];
        $rules = dict['baz' => vec['array', 'required_array_keys:foo,fee,laa']];
        $validator = self::validator($data, $rules, $trans, dict[], dict[]);
        self::assertTrue($validator->passes());
    }

    public function testArrayKeysValidationPassedWithPartialMatch(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data =
            dict['baz' => dict['foo' => 'bar', 'fee' => 'faa', 'laa' => 'lee']];
        $rules = dict['baz' => vec['array', 'required_array_keys:foo,fee']];
        $validator = self::validator($data, $rules, $trans, dict[], dict[]);
        self::assertTrue($validator->passes());
    }

    public function testArrayKeysValidationFailsWithMissingKey(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_array_keys' =>
                    'The :attribute field must contain entries for :values',
            ],
            'en',
        );
        $data =
            dict['baz' => dict['foo' => 'bar', 'fee' => 'faa', 'laa' => 'lee']];
        $rules =
            dict['baz' => vec['array', 'required_array_keys:foo,fee,boo,bar']];
        $validator = self::validator($data, $rules, $trans, dict[], dict[]);
        self::assertFalse($validator->passes());
        self::assertSame(
            'The baz field must contain entries for foo, fee, boo, bar',
            $validator->messages()->first('baz'),
        );
    }

    public function testArrayKeysValidationFailsWithNotAnArray(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_array_keys' =>
                    'The :attribute field must contain entries for :values',
            ],
            'en',
        );
        $data = dict['baz' => 'no an array'];
        $rules = dict['baz' => vec['required_array_keys:foo,fee,boo,bar']];
        $validator = self::validator($data, $rules, $trans, dict[], dict[]);
        self::assertFalse($validator->passes());
        self::assertSame(
            'The baz field must contain entries for foo, fee, boo, bar',
            $validator->messages()->first('baz'),
        );
    }

    public function testMessagesDefaultWhenUsingSizeSpecificCustomMessages(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict[
            'array_data' => vec[0, 0, 0],
            'some_more_array_data' => vec[0, 0, 0, 0],
            'numeric_data' => 5,
        ];
        $rules = dict[
            'array_data' => 'array|max:1',
            'some_more_array_data' => 'array|max:3',
            'numeric_data' => 'integer|max:2',
        ];
        $messages =
            dict['max' => dict['array' => ':attribute must be up to :max']];
        $validator = self::validator($data, $rules, $trans, $messages, dict[]);
        self::assertSame(
            dict[
                'array_data' => vec['array data must be up to 1'],
                'some_more_array_data' =>
                    vec['some more array data must be up to 3'],
                'numeric_data' => vec['validation.max.numeric'],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testInputIsReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.email' => ':input is not a valid email'],
            'en',
        );
        $v = self::validator(
            dict['email' => 'a@@s'],
            dict['email' => 'email'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'a@@s is not a valid email',
            $v->messages()->first('email'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.email' => ':input is not a valid email'],
            'en',
        );
        $v = self::validator(
            dict['email' => null],
            dict['email' => 'email'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'empty is not a valid email',
            $v->messages()->first('email'),
        );
    }

    public function testDisplayableValuesAreReplaced(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $trans->addLines(dict['validation.values.color.1' => 'red'], 'en');
        $v = self::validator(
            dict['color' => '1', 'bar' => ''],
            dict['bar' => 'RequiredIf:color,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The bar field is required when color is red.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $trans->addLines(
            dict['validation.values.subscribe.false' => 'false'],
            'en',
        );
        $v = self::validator(
            dict['subscribe' => false, 'bar' => ''],
            dict['bar' => 'RequiredIf:subscribe,false'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The bar field is required when subscribe is false.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_if' =>
                    'The :attribute field is required when :other is :value.',
            ],
            'en',
        );
        $trans->addLines(
            dict['validation.values.subscribe.true' => 'true'],
            'en',
        );
        $v = self::validator(
            dict['subscribe' => true, 'bar' => ''],
            dict['bar' => 'RequiredIf:subscribe,true'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The bar field is required when subscribe is true.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_unless' =>
                    'The :attribute field is required unless :other is in :values.',
            ],
            'en',
        );
        $trans->addLines(dict['validation.values.color.1' => 'red'], 'en');
        $v = self::validator(
            dict['color' => '2', 'bar' => ''],
            dict['bar' => 'RequiredUnless:color,1'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The bar field is required unless color is in red.',
            $v->messages()->first('bar'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.in' => ':attribute must be included in :values.'],
            'en',
        );
        $trans->addLines(dict['validation.values.type.5' => 'Short'], 'en');
        $trans->addLines(dict['validation.values.type.300' => 'Long'], 'en');
        $v = self::validator(
            dict['type' => '4'],
            dict['type' => 'in:5,300'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'type must be included in Short, Long.',
            $v->messages()->first('type'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.date_equals' =>
                    'The :attribute must be a date equal to :date.',
            ],
            'en',
        );
        $trans->addLines(
            dict['validation.values.date.tomorrow' => 'the day after today'],
            'en',
        );
        $v = self::validator(
            dict['date' => \date('Y-m-d')],
            dict['date' => 'date_equals:tomorrow'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'The date must be a date equal to the day after today.',
            $v->messages()->first('date'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.in' => ':attribute must be included in :values.'],
            'en',
        );
        $customValues = dict['type' => dict['5' => 'Short', '300' => 'Long']];
        $v = self::validator(
            dict['type' => '4'],
            dict['type' => 'in:5,300'],
            $trans,
        );
        $v->addCustomValues($customValues);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'type must be included in Short, Long.',
            $v->messages()->first('type'),
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.in' => ':attribute must be included in :values.'],
            'en',
        );
        $customValues = dict['type' => dict['5' => 'Short', '300' => 'Long']];
        $v = self::validator(
            dict['type' => '4'],
            dict['type' => 'in:5,300'],
            $trans,
        );
        $v->setValueNames($customValues);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'type must be included in Short, Long.',
            $v->messages()->first('type'),
        );
    }

    public function testBeforeAndAfterWithFormat(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => '31/12/2000'],
            dict['x' => 'before:31/02/2012'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => vec['31/12/2000']],
            dict['x' => 'before:31/02/2012'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '31/12/2000'],
            dict['x' => 'date_format:d/m/Y|before:31/12/2012'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '31/12/2012'],
            dict['x' => 'after:31/12/2000'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => vec['31/12/2012']],
            dict['x' => 'after:31/12/2000'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '31/12/2012'],
            dict['x' => 'date_format:d/m/Y|after:31/12/2000'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2013'],
            dict['start' => 'after:01/01/2000', 'ends' => 'after:start'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2013'],
            dict[
                'start' => 'date_format:d/m/Y|after:31/12/2000',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2000'],
            dict['start' => 'after:31/12/2000', 'ends' => 'after:start'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2000'],
            dict[
                'start' => 'date_format:d/m/Y|after:31/12/2000',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2013'],
            dict['start' => 'before:ends', 'ends' => 'after:start'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2013'],
            dict[
                'start' => 'date_format:d/m/Y|before:ends',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2000'],
            dict['start' => 'before:ends', 'ends' => 'after:start'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => '31/12/2000'],
            dict[
                'start' => 'date_format:d/m/Y|before:ends',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => 'invalid', 'ends' => 'invalid'],
            dict[
                'start' => 'date_format:d/m/Y|before:ends',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => null],
            dict[
                'start' => 'date_format:d/m/Y|before:ends',
                'ends' => 'date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => null],
            dict[
                'start' => 'date_format:d/m/Y|before:ends',
                'ends' => 'nullable|date_format:d/m/Y|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => null],
            dict['start' => 'before:ends'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => '31/12/2012', 'ends' => null],
            dict['start' => 'before:ends', 'ends' => 'nullable'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|after:yesterday|before:tomorrow'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|after:today'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|before:today'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('Y-m-d')],
            dict['x' => 'after:yesterday|before:tomorrow'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('Y-m-d')],
            dict['x' => 'after:today'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('Y-m-d')],
            dict['x' => 'before:today'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict[
                'x' =>
                    'date_format:Y-m-d H:i:s|before:2012-01-01 17:44:01|after:2012-01-01 17:43:59',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict['x' => 'date_format:Y-m-d H:i:s|before:2012-01-01 17:44:00'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict['x' => 'date_format:Y-m-d H:i:s|after:2012-01-01 17:44:00'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict['x' => 'date_format:H:i:s|before:17:44:01|after:17:43:59'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict['x' => 'date_format:H:i:s|before:17:44:00'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict['x' => 'date_format:H:i:s|after:17:44:00'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44'],
            dict['x' => 'date_format:H:i|before:17:45|after:17:43'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '17:44'],
            dict['x' => 'date_format:H:i|before:17:44'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44'],
            dict['x' => 'date_format:H:i|after:17:44'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2038-01-18', '2018-05-12' => '2038-01-19'],
            dict['x' => 'date_format:Y-m-d|before:2018-05-12'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '1970-01-02', '2018-05-12' => '1970-01-01'],
            dict['x' => 'date_format:Y-m-d|after:2018-05-12'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['from' => '2020-08-05', 'to' => '2020-06-08'],
            dict[
                'from' => 'date_format:Y-m-d|before:to',
                'to' => 'date_format:Y-d-m',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['from' => '2020-05-08', 'to' => '2020-08-06'],
            dict[
                'from' => 'date_format:Y-m-d',
                'to' => 'date_format:Y-d-m|after:from',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testWeakBeforeAndAfter(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'before_or_equal:2012-01-15'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'before_or_equal:2012-01-16'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'before_or_equal:2012-01-14'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '15/01/2012'],
            dict['x' => 'date_format:d/m/Y|before_or_equal:15/01/2012'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '15/01/2012'],
            dict['x' => 'date_format:d/m/Y|before_or_equal:14/01/2012'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|before_or_equal:today'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|before_or_equal:tomorrow'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|before_or_equal:yesterday'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'after_or_equal:2012-01-15'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'after_or_equal:2012-01-14'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-15'],
            dict['x' => 'after_or_equal:2012-01-16'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '15/01/2012'],
            dict['x' => 'date_format:d/m/Y|after_or_equal:15/01/2012'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '15/01/2012'],
            dict['x' => 'date_format:d/m/Y|after_or_equal:16/01/2012'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|after_or_equal:today'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|after_or_equal:yesterday'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => \date('d/m/Y')],
            dict['x' => 'date_format:d/m/Y|after_or_equal:tomorrow'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict[
                'x' =>
                    'date_format:Y-m-d H:i:s|before_or_equal:2012-01-01 17:44:00|after_or_equal:2012-01-01 17:44:00',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict[
                'x' =>
                    'date_format:Y-m-d H:i:s|before_or_equal:2012-01-01 17:43:59',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '2012-01-01 17:44:00'],
            dict[
                'x' =>
                    'date_format:Y-m-d H:i:s|after_or_equal:2012-01-01 17:44:01',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict[
                'x' =>
                    'date_format:H:i:s|before_or_equal:17:44:00|after_or_equal:17:44:00',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict['x' => 'date_format:H:i:s|before_or_equal:17:43:59'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44:00'],
            dict['x' => 'date_format:H:i:s|after_or_equal:17:44:01'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44'],
            dict[
                'x' =>
                    'date_format:H:i|before_or_equal:17:44|after_or_equal:17:44',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => '17:44'],
            dict['x' => 'date_format:H:i|before_or_equal:17:43'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => '17:44'],
            dict['x' => 'date_format:H:i|after_or_equal:17:45'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '2012-01-14', 'bar' => '2012-01-15'],
            dict['foo' => 'before_or_equal:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '2012-01-15', 'bar' => '2012-01-15'],
            dict['foo' => 'before_or_equal:bar'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '2012-01-15 13:00', 'bar' => '2012-01-15 12:00'],
            dict['foo' => 'before_or_equal:bar'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '2012-01-15 11:00', 'bar' => null],
            dict[
                'foo' => 'date_format:Y-m-d H:i|before_or_equal:bar',
                'bar' => 'date_format:Y-m-d H:i',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '2012-01-15 11:00', 'bar' => null],
            dict[
                'foo' => 'date_format:Y-m-d H:i|before_or_equal:bar',
                'bar' => 'date_format:Y-m-d H:i|nullable',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '2012-01-15 11:00', 'bar' => null],
            dict['foo' => 'before_or_equal:bar'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '2012-01-15 11:00', 'bar' => null],
            dict['foo' => 'before_or_equal:bar', 'bar' => 'nullable'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['from' => '2020-08-05', 'to' => '2020-05-08'],
            dict[
                'from' => 'date_format:Y-m-d|before_or_equal:to',
                'to' => 'date_format:Y-d-m',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['from' => '2020-05-08', 'to' => '2020-08-05'],
            dict[
                'from' => 'date_format:Y-m-d',
                'to' => 'date_format:Y-d-m|after_or_equal:from',
            ],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testCustomReplacersAreCalled(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.required' => 'foo bar'], 'en');
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'Required'],
            $trans,
        );
        $v->addReplacer(
            'required',
            ($message, $_attribute, $_rule, $_parameters, $_validator) ==>
                Str\replace($message, 'bar', 'taylor'),
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('foo taylor', $v->messages()->first('name'));
    }

    public function testValidateDecimal(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => 'asdad'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.2345'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.234'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '-1.234'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.23'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '+1.23'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.2'],
            dict['foo' => 'Decimal:2,3'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.23'],
            dict['foo' => 'Decimal:2'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '-1.23'],
            dict['foo' => 'Decimal:2'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.233'],
            dict['foo' => 'Decimal:2'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.2'],
            dict['foo' => 'Decimal:2'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1'],
            dict['foo' => 'Decimal:0,1'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.2'],
            dict['foo' => 'Decimal:0,1'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '-1.2'],
            dict['foo' => 'Decimal:0,1'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.23'],
            dict['foo' => 'Decimal:0,1'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.8888888888'],
            dict['foo' => 'Decimal:10'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Min:1.88888888888888888889'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Min:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Max:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Max:1.88888888888888888887'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Max:1.88888888888888888887'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Size:1.88888888888888888889'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Size:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888889'],
            dict[
                'foo' =>
                    'Decimal:20|Between:1.88888888888888888886,1.88888888888888888888',
            ],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888887'],
            dict[
                'foo' =>
                    'Decimal:20|Between:1.88888888888888888886,1.88888888888888888888',
            ],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Gt:1.88888888888888888888'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888889'],
            dict['foo' => 'Decimal:20|Gt:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888888',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Gt:bar'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888889',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Gt:bar'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Lt:1.88888888888888888888'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888887'],
            dict['foo' => 'Decimal:20|Lt:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888888',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Lt:bar'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888887',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Lt:bar'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888887'],
            dict['foo' => 'Decimal:20|Gte:1.88888888888888888888'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Gte:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888887',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Gte:bar'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888888',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Gte:bar'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888889'],
            dict['foo' => 'Decimal:20|Lte:1.88888888888888888888'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Lte:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888889',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Lte:bar'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict[
                'foo' => '1.88888888888888888888',
                'bar' => '1.88888888888888888888',
            ],
            dict['foo' => 'Decimal:20|Lte:bar'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888889'],
            dict['foo' => 'Decimal:20|Max:1.88888888888888888888'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.88888888888888888888'],
            dict['foo' => 'Decimal:20|Max:1.88888888888888888888'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict[
                // these are the same number
                'decimal' => '0.555',
                'scientific' => '5.55e-1',
            ],
            dict[
                'decimal' => 'Decimal:0,2',
                'scientific' => 'Decimal:0,2',
            ],
            $trans,
        );
        self::assertSame(vec['decimal', 'scientific'], $v->errors()->keys());
        $v = self::validator(
            dict[
                // these are the same number
                'decimal' => '0.555',
                'scientific' => '5.55e-1',
            ],
            dict[
                'decimal' => 'Decimal:0,3',
                'scientific' => 'Decimal:0,3',
            ],
            $trans,
        );
        self::assertSame(vec['scientific'], $v->errors()->keys());
        $v = self::validator(
            dict['foo' => '+'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '-'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['foo' => '10@12'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->fails());

        $v = self::validator(
            dict['foo' => '+123'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '-123'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '+123.'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '-123.'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '123.'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '123.'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '123.34'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => '123.34'],
            dict['foo' => 'Decimal:0,2'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => 123],
            dict['foo' => 'Decimal:0'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => 1.23],
            dict['foo' => 'Decimal:0,3'],
            $trans,
        );
        self::assertTrue($v->passes());

        $v = self::validator(
            dict['foo' => '1e5'],
            dict['foo' => 'Decimal:0'],
            $trans,
        );
        self::assertFalse($v->passes());

        $v = self::validator(
            dict['foo' => '1.5e3'],
            dict['foo' => 'Decimal:0,3'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidateInArray(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => vec[1, 2, 3], 'bar' => vec[1, 2]],
            dict['foo.*' => 'in_array:bar.*'],
            $trans,
        );
        self::assertFalse($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => vec[1, 2], 'bar' => vec[1, 2, 3]],
            dict['foo.*' => 'in_array:bar.*'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[dict['bar_id' => 5], dict['bar_id' => 2]],
                'bar' => vec[dict['id' => 1, 0 => dict['id' => 2]]],
            ],
            dict['foo.*.bar_id' => 'in_array:bar.*.id'],
            $trans,
        );
        self::assertFalse($v->passes());
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict[
                'foo' => vec[dict['bar_id' => 1], dict['bar_id' => 2]],
                'bar' => vec[dict['id' => 1, 0 => dict['id' => 2]]],
            ],
            dict['foo.*.bar_id' => 'in_array:bar.*.id'],
            $trans,
        );
        self::assertTrue($v->passes());
        $trans->addLines(
            dict[
                'validation.in_array' =>
                    'The value of :attribute does not exist in :other.',
            ],
            'en',
        );
        $v = self::validator(
            dict['foo' => vec[1, 2, 3], 'bar' => vec[1, 2]],
            dict['foo.*' => 'in_array:bar.*'],
            $trans,
        );
        self::assertSame(
            'The value of foo.2 does not exist in bar.*.',
            $v->messages()->first('foo.2'),
        );
    }

    public function testValidateDistinctForTopLevelArrays(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v =
            self::validator(vec['foo', 'foo'], dict['*' => 'distinct'], $trans);
        self::assertFalse($v->passes());
        $v = self::validator(
            vec['bar', 'foo', 'foo'],
            dict['*' => 'distinct'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(vec[1, 2], $v->errors()->keys());
        $v = self::validator(
            vec[dict['foo' => 1], dict['foo' => 1]],
            dict['*' => 'array', '*.foo' => 'distinct'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            vec[dict['foo' => 'a'], dict['foo' => 'A']],
            dict['*' => 'array', '*.foo' => 'distinct:ignore_case'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            vec[
                dict['foo' => vec[dict['id' => 1]]],
                dict['foo' => vec[dict['id' => 1]]],
            ],
            dict[
                '*' => 'array',
                '*.foo' => 'array',
                '*.foo.*.id' => 'distinct',
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            vec['foo', 'foo'],
            dict['*' => 'distinct'],
            $trans,
            dict['*.distinct' => 'There is a duplication!'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('There is a duplication!', $v->messages()->first('0'));
        self::assertSame('There is a duplication!', $v->messages()->first('1'));
    }

    public function testDotPlaceholdersInParametersAreReplacedIn(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required_without' =>
                    'The :attribute field is required when :values is not present.',
            ],
            'en',
        );
        // Single parameter
        $v = self::validator(
            vec[],
            dict['name' => 'required_without:user\\.name'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The name field is required when user.name is not present.',
            $v->messages()->first(),
        );
        // Multiple parameters
        $v = self::validator(
            vec[],
            dict['name' => 'required_without:user\\.name,admin\\.name'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The name field is required when user.name / admin.name is not present.',
            $v->messages()->first(),
        );
    }

    public function testExcludingArrays(): void {
        $validator = self::validator(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            dict['users' => 'array', 'users.*.name' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = false;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            $validator->validated(),
        );
        $validator = self::validator(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            dict['users' => 'array', 'users.*.name' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['users' => vec[dict['name' => 'Mohamed']]],
            $validator->validated(),
        );
        $validator = self::validator(
            dict[
                'admin' => dict['name' => 'Mohamed', 'location' => 'cairo'],
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            dict[
                'admin' => 'array',
                'admin.name' => 'string',
                'users' => 'array',
                'users.*.name' => 'string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict[
                'admin' => dict['name' => 'Mohamed'],
                'users' => vec[dict['name' => 'Mohamed']],
            ],
            $validator->validated(),
        );
        $validator = self::validator(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            dict['users' => 'array'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            $validator->validated(),
        );
        $validator = self::validator(
            dict['users' => vec['mohamed', 'zain']],
            dict['users' => 'array', 'users.*' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['users' => vec['mohamed', 'zain']],
            $validator->validated(),
        );
        $validator = self::validator(
            dict[
                'users' => dict[
                    'admins' => vec[dict['name' => 'mohamed', 'job' => 'dev']],
                    'unvalidated' => 'foobar',
                ],
            ],
            dict[
                'users' => 'array',
                'users.admins' => 'array',
                'users.admins.*.name' => 'string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['users' => dict['admins' => vec[dict['name' => 'mohamed']]]],
            $validator->validated(),
        );
        $validator = self::validator(
            dict['users' => vec[1, 2, 3]],
            dict['users' => 'array|max:10'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['users' => vec[1, 2, 3]],
            $validator->validated(),
        );
        $validator = self::validator(
            dict[
                'users' =>
                    vec[dict['name' => 'Mohamed', 'location' => 'cairo']],
            ],
            dict['users' => 'list', 'users.*.name' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $validator->excludeUnvalidatedArrayKeys = true;
        self::assertTrue($validator->passes());
        self::assertSame(
            dict['users' => vec[dict['name' => 'Mohamed']]],
            $validator->validated(),
        );
    }

    public function testExcludeValuesAreReallyRemoved(): void {
        $validator = self::validator(
            dict['cat' => 'Tom', 'mouse' => 'Jerry'],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_if:cat,Tom|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['cat' => 'Tom'], $validator->validated());
        self::assertSame(dict['cat' => 'Tom'], $validator->valid());
        self::assertSame(dict[], $validator->invalid());
        $validator = self::validator(
            dict['cat' => 'Tom', 'mouse' => null],
            dict[
                'cat' => 'required|string',
                'mouse' => 'exclude_if:cat,Felix|required|string',
            ],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->fails());
        self::assertSame(dict['cat' => 'Tom'], $validator->valid());
        self::assertSame(dict['mouse' => null], $validator->invalid());
    }

    public function testExcludeWithValuesAreReallyRemoved(): void {
        $validator = self::validator(
            dict['cat' => 'Tom', 'mouse' => 'Jerry'],
            dict['cat' => 'string', 'mouse' => 'string|exclude_with:cat'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($validator->passes());
        self::assertSame(dict['cat' => 'Tom'], $validator->validated());
        self::assertSame(dict['cat' => 'Tom'], $validator->valid());
        self::assertSame(dict[], $validator->invalid());
    }

    public function testArrayKeysWithDotIntegerMin(): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict['foo.bar' => -1];
        $rules = dict['foo\\.bar' => 'integer|min:1'];
        $expectedResult = dict['foo.bar' => vec['validation.min.numeric']];
        $validator = self::validator($data, $rules, $trans, dict[], dict[]);
        self::assertEquals(
            $expectedResult,
            $validator->getMessageBag()->getMessages(),
        );
    }

    public function testItTrimsSpaceFromParameters(): void {
        $trans = self::getIlluminateArrayTranslator();

        $validator = self::validator(
            dict[
                'min' => ' 20 ',
                'min_str' => ' abc ',
                'multiple_of' => ' 0.5 ',
                'between' => "\n 5 \n",
                'between_str' => ' abc ',
                'gt' => "\t5 ",
                'gt_field' => "\t5 ",
                'gt_str' => ' abc ',
                'lt' => "\t5 ",
                'lt_field' => "\t5 ",
                'lt_str' => ' abc ',
                'gte' => "\t5 ",
                'gte_field' => "\t5 ",
                'gte_str' => ' abc ',
                'lte' => "\t5 ",
                'lte_field' => "\t5 ",
                'lte_str' => ' abc ',
                'max' => ' 20 ',
                'max_str' => ' abc ',
                'size' => ' 20 ',
                'size_str' => ' abc ',
                'foo' => '4',
                ' foo' => ' 5',
                ' foo ' => ' 6 ',
                'foo_str' => 'abcd',
                ' foo_str' => ' abcd',
                ' foo_str ' => ' abcd ',
            ],
            dict[
                'min' => 'numeric|min: 20',
                'min_str' => 'min: 5',
                'multiple_of' => 'multiple_of:0.25 ',
                'between' => "numeric|between:\t 4, 6\n",
                'between_str' => "between:\t 5, 6\n",
                'gt' => 'numeric|gt: 4',
                'gt_field' => 'numeric|gt:foo',
                'gt_str' => 'gt:foo_str',
                'lt' => 'numeric|lt: 6',
                'lt_field' => 'numeric|lt: foo ',
                'lt_str' => 'lt: foo_str ',
                'gte' => 'numeric|gte: 5',
                'gte_field' => 'numeric|gte: foo',
                'gte_str' => 'gte: foo_str',
                'lte' => 'numeric|lte: 5',
                'lte_field' => 'numeric|lte: foo',
                'lte_str' => 'lte: foo_str',
                'max' => 'numeric|max: 20',
                'max_str' => 'max: 5',
                'size' => 'numeric|size: 20',
                'size_str' => 'size: 5',
            ],
            $trans,
            dict[],
            dict[],
        );
        self::assertTrue($validator->passes());

        $validator = self::validator(
            dict[
                'min' => ' 20 ',
                'min_str' => ' abc ',
                'multiple_of' => ' 0.5 ',
                'between' => "\n 5 \n",
                'between_str' => ' abc ',
                'gt' => "\t5 ",
                'gt_field' => "\t5 ",
                'gt_str' => ' abc ',
                'lt' => "\t5 ",
                'lt_field' => "\t5 ",
                'lt_str' => ' abc ',
                'gte' => "\t5 ",
                'gte_field' => "\t5 ",
                'gte_str' => ' abc ',
                'lte' => "\t5 ",
                'lte_field' => "\t5 ",
                'lte_str' => ' abc ',
                'max' => ' 20 ',
                'max_str' => ' abc ',
                'size' => ' 20 ',
                'size_str' => ' abc ',
                'foo' => '4',
                ' foo' => ' 5',
                ' foo ' => ' 6 ',
                'foo_str' => 'abcd',
                ' foo_str' => ' abcd',
                ' foo_str ' => ' abcd ',
            ],
            dict[
                'min' => 'numeric|min: 21',
                'min_str' => 'min: 6',
                'multiple_of' => 'multiple_of:0.3 ',
                'between' => "numeric|between:\t 6, 7\n",
                'between_str' => "between:\t 6, 7\n",
                'gt' => 'numeric|gt: 5',
                'gt_field' => 'numeric|gt: foo ',
                'gt_str' => 'gt: foo_str',
                'lt' => 'numeric|lt: 5',
                'lt_field' => 'numeric|lt: foo',
                'lt_str' => 'lt: foo_str',
                'gte' => 'numeric|gte: 6',
                'gte_field' => 'numeric|gte: foo ',
                'gte_str' => 'gte: foo_str ',
                'lte' => 'numeric|lte: 4',
                'lte_field' => 'numeric|lte:foo',
                'lte_str' => 'lte:foo_str',
                'max' => 'numeric|max: 19',
                'max_str' => 'max: 4',
                'size' => 'numeric|size: 19',
                'size_str' => 'size: 4',
            ],
            $trans,
            dict[],
            dict[],
        );
        self::assertSame(
            vec[
                'min',
                'min_str',
                'multiple_of',
                'between',
                'between_str',
                'gt',
                'gt_field',
                'gt_str',
                'lt',
                'lt_field',
                'lt_str',
                'gte',
                'gte_field',
                'gte_str',
                'lte',
                'lte_field',
                'lte_str',
                'max',
                'max_str',
                'size',
                'size_str',
            ],
            $validator->messages()->keys(),
        );
    }

    public function testSometimesWorksOnNestedArrays(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => dict['bar' => dict['baz' => '']]],
            dict['foo.bar.baz' => 'sometimes|required'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertEquals(
            dict['foo.bar.baz' => dict['Required' => vec[]]],
            $v->failed(),
        );
        $v = self::validator(
            dict['foo' => dict['bar' => dict['baz' => 'nonEmpty']]],
            dict['foo.bar.baz' => 'sometimes|required'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    // nestedSometimesMissingStringProvider, inlined.
    private static function nestedSometimesMissingString(
    ): vec<(dict<arraykey, mixed>, string, string, string, string)> {
        return vec[
            tuple(
                dict['profile' => dict['age' => '__missing__']],
                'profile.age',
                'profile.age',
                'integer',
                'Integer',
            ),
            tuple(
                dict['profile' => dict['status' => '__missing__']],
                'profile.status',
                'profile.status',
                'in:active,inactive',
                'In',
            ),
            tuple(
                dict['items' => vec[dict['quantity' => '__missing__']]],
                'items.*.quantity',
                'items.0.quantity',
                'integer',
                'Integer',
            ),
            tuple(
                dict['items' => vec['__missing__']],
                'items.*',
                'items.0',
                'integer',
                'Integer',
            ),
            tuple(
                dict[
                    'groups' => vec[
                        dict['items' => vec[dict['quantity' => '__missing__']]],
                    ],
                ],
                'groups.*.items.*.quantity',
                'groups.0.items.0.quantity',
                'integer',
                'Integer',
            ),
        ];
    }

    public function testSometimesValidatesNestedMissingString(): void {
        foreach (self::nestedSometimesMissingString() as $case) {
            list($data, $attribute, $failedAttribute, $rule, $failedRule) =
                $case;
            $v = self::validator(
                $data,
                dict[$attribute => 'sometimes|'.$rule],
                self::getIlluminateArrayTranslator(),
            );
            self::assertFalse($v->passes());
            self::assertArrayHasKey(
                $failedRule,
                $v->failed()[$failedAttribute] ?? dict[],
            );
        }
    }

    public function testSometimesRejectsInvalidNestedDataFromValidated(): void {
        foreach (self::nestedSometimesMissingString() as $case) {
            list($data, $attribute, $_, $rule, $_) = $case;
            $v = self::validator(
                $data,
                dict[$attribute => 'sometimes|'.$rule],
                self::getIlluminateArrayTranslator(),
            );
            self::assertThrows(
                ValidationException::class,
                () ==> $v->validated(),
            );
        }
    }

    public function testSometimesAllowsMissingAndValidNestedValues(): void {
        $data = dict[
            'items' => vec[
                dict['quantity' => '__missing__'],
                dict[],
                dict['quantity' => null],
            ],
        ];
        $v = self::validator(
            $data,
            dict['items.*.quantity' => 'sometimes|nullable|in:__missing__'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
        self::assertEquals(
            dict[
                'items' => dict[
                    0 => dict['quantity' => '__missing__'],
                    2 => dict['quantity' => null],
                ],
            ],
            $v->validated(),
        );
    }

    public function testSometimesDistinguishesMissingFromNullNestedValues(
    ): void {
        $v = self::validator(
            dict['items' => vec[dict[], dict['quantity' => null]]],
            dict['items.*.quantity' => 'sometimes|required|integer'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertFalse($v->passes());
        self::assertEquals(
            dict['items.1.quantity' => dict['Required' => vec[]]],
            $v->failed(),
        );
    }

    public function testAfterCallbacksAreCalledWithValidatorInstance(): void {
        $called = new \HH\Lib\Ref(false);
        $v = self::validator(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'Same:baz'],
            self::getIlluminateArrayTranslator(),
        );
        $v->after((Validator $validator) ==> {
            $called->value = true;
            // For asserting we can actually work with the instance
            $validator->errors()->add('bar', 'foo');
        });
        self::assertFalse($v->passes());
        self::assertTrue($called->value);
        self::assertTrue($v->errors()->has('bar'));
    }

    public function testSometimesWorksOnArrays(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => vec['bar', 'baz', 'moo']],
            dict['foo' => 'sometimes|required|between:5,10'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertNotEmpty($v->failed());
        $v = self::validator(
            dict['foo' => vec['bar', 'baz', 'moo', 'pew', 'boom']],
            dict['foo' => 'sometimes|required|between:5,10'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidateThrowsOnFail(): void {
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['baz' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertThrows(ValidationException::class, () ==> $v->validate());
    }

    public function testValidatedThrowsOnFail(): void {
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['baz' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertThrows(ValidationException::class, () ==> $v->validated());
    }

    public function testValidatedThrowsOnFailEvenAfterPassesCall(): void {
        $v = self::validator(
            dict['foo' => 'bar'],
            dict['baz' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->passes();
        self::assertThrows(ValidationException::class, () ==> $v->validated());
    }

    // Upstream's mocked translator expects get() never to be called; the
    // observable part is that nothing fails.
    public function testHasNotFailedValidationRules(): void {
        $v = self::validator(
            dict['foo' => 'taylor'],
            dict['name' => 'Confirmed'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
        self::assertEmpty($v->failed());
    }

    public function testSometimesCanSkipRequiredRules(): void {
        $v = self::validator(
            dict[],
            dict['name' => 'sometimes|required'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
        self::assertEmpty($v->failed());
    }

    public function testInValidatableRulesReturnsValid(): void {
        $v = self::validator(
            dict['foo' => 'taylor'],
            dict['name' => 'Confirmed'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
    }

    public function testNestedAttributesAreReplacedInDimensions(): void {
        // Knowing that demo image.png has width = 3 and height = 2
        $uploadedFile = new \Illuminate\Http\UploadedFile(
            __DIR__.'/Fixtures/image.png',
            '',
            null,
            null,
            true,
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.dimensions' => ':min_width :max_height :ratio'],
            'en',
        );
        $v = self::validator(
            dict['x' => $uploadedFile],
            dict['x' => 'dimensions:min_width=10,max_height=20,ratio=1'],
            $trans,
        );
        $v->messages()->setFormat(':message');
        self::assertTrue($v->fails());
        self::assertSame('10 20 1', $v->messages()->first('x'));

        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.dimensions' => ':width :height :ratio'],
            'en',
        );
        $v = self::validator(
            dict['x' => $uploadedFile],
            dict['x' => 'dimensions:min_width=10,max_height=20,ratio=1'],
            $trans,
        );
        $v->messages()->setFormat(':message');
        self::assertTrue($v->fails());
        self::assertSame(':width :height 1', $v->messages()->first('x'));
    }

    public function testInlineAttributeNamesAreReplacedInArraysFromNestedRules(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.required' => ':attribute is required!'],
            'en',
        );
        $v = new Validator(
            $trans,
            dict['users' => vec[dict['name' => 'Taylor']]],
            dict[
                'users.*' => \Illuminate\Validation\Rule::forEach(
                    ($_, $_, $_, $_) ==> dict['id' => 'required'],
                ),
            ],
            dict[],
            dict['users.*.id' => 'User ID'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'User ID is required!',
            $v->messages()->first('users.0.id'),
        );
    }

    public function testTranslatedAttributeNamesAreReplacedInArraysFromNestedRules(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.required' => ':attribute is required!',
                'validation.attributes' => dict['users.*.id' => 'User ID'],
            ],
            'en',
        );
        $v = new Validator(
            $trans,
            dict['users' => vec[dict['name' => 'Taylor']]],
            dict[
                'users.*' => \Illuminate\Validation\Rule::forEach(
                    ($_, $_, $_, $_) ==> dict['id' => 'required'],
                ),
            ],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'User ID is required!',
            $v->messages()->first('users.0.id'),
        );
    }

    public function testInputIsReplacedByItsDisplayableValue(): void {
        $frameworks = dict['1' => 'Laravel', '2' => 'Symfony', '3' => 'Rails'];
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.framework_php' =>
                    ':input is not a valid PHP Framework',
            ],
            'en',
        );
        $v = self::validator(
            dict['framework' => 3],
            dict['framework' => 'framework_php'],
            $trans,
        );
        $v->addExtension(
            'framework_php',
            ($_attribute, $value, $_parameters, $_validator) ==>
                $value === 1 || $value === 2,
        );
        $v->addCustomValues(dict['framework' => $frameworks]);
        self::assertFalse($v->passes());
        self::assertSame(
            'Rails is not a valid PHP Framework',
            $v->messages()->first('framework'),
        );
    }

    public function testDisplayableAttributesAreReplacedInCustomReplacers(
    ): void {
        $extension = (
            string $_attribute,
            mixed $value,
            vec<string> $parameters,
            Validator $validator,
        ): bool ==> {
            $other = Arr::get($validator->getData(), $parameters[0]);
            return Str\slice($value as string, 0, 1) ===
                Str\slice($other as string, 0, 1);
        };
        $replacer = (
            string $message,
            string $_attribute,
            string $_rule,
            vec<string> $parameters,
            Validator $validator,
        ): string ==> Str\replace(
            $message,
            ':other',
            $validator->getDisplayableAttribute($parameters[0]),
        );

        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.alliteration' =>
                    ':attribute needs to begin with the same letter as :other',
            ],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes.firstname' => 'Firstname'],
            'en',
        );
        $trans->addLines(
            dict['validation.attributes.lastname' => 'Lastname'],
            'en',
        );
        $v = self::validator(
            dict['firstname' => 'Bob', 'lastname' => 'Smith'],
            dict['lastname' => 'alliteration:firstname'],
            $trans,
        );
        $v->addExtension('alliteration', $extension);
        $v->addReplacer('alliteration', $replacer);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Lastname needs to begin with the same letter as Firstname',
            $v->messages()->first('lastname'),
        );

        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.alliteration' =>
                    ':attribute needs to begin with the same letter as :other',
            ],
            'en',
        );
        $v = self::validator(
            dict['firstname' => 'Bob', 'lastname' => 'Smith'],
            dict['lastname' => 'alliteration:firstname'],
            $trans,
        );
        $v->addCustomAttributes(
            dict['firstname' => 'Firstname', 'lastname' => 'Lastname'],
        );
        $v->addExtension('alliteration', $extension);
        $v->addReplacer('alliteration', $replacer);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            'Lastname needs to begin with the same letter as Firstname',
            $v->messages()->first('lastname'),
        );
    }

    public function testCustomValidationLinesForSizeRules(): void {
        $trans = self::getIlluminateArrayTranslator();
        ($trans->getLoader() as ArrayLoader)->addMessages(
            'en',
            'validation',
            dict[
                'required' => 'required!',
                'custom' => dict[
                    'image' => dict[
                        'gte' => dict[
                            'file' => 'Custom message for image files.',
                            'string' => 'Custom message for image filenames.',
                        ],
                    ],
                ],
            ],
        );
        $v = self::validator(
            dict['image' => 'image.png'],
            dict['image' => 'gte:50'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Custom message for image filenames.',
            $v->messages()->first('image'),
        );
        $file =
            new \Illuminate\Http\UploadedFile(__FILE__, '', null, null, true);
        $v = self::validator(
            dict['image' => $file],
            dict['image' => 'gte:50'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'Custom message for image files.',
            $v->messages()->first('image'),
        );
    }

    // ValidationException is final here, and setException() takes a
    // factory, so the custom exception is a prepared instance.
    public function testCustomException(): void {
        $v = self::validator(
            dict['name' => ''],
            dict['name' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $exception = new ValidationException($v);
        $v->setException($_ ==> $exception);
        try {
            $v->validate();
            self::fail('Expected a ValidationException.');
        } catch (ValidationException $e) {
            self::assertSame($exception, $e);
        }
    }

    public function testCustomValidationIsAppendedToMessages(): void {
        $validator = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['foo' => true],
            dict[
                'foo' => new \Illuminate\Validation\ClosureValidationRule(
                    ($_attribute, $_value, $fail) ==> {
                        $fail(':attribute must be false');
                    },
                ),
            ],
            dict['foo.required' => 'Foo is required'],
        );
        self::assertFalse($validator->passes());
        self::assertEquals(
            dict['foo' => vec['foo must be false']],
            $validator->errors()->messages(),
        );
    }

    public function testInlineValidationMessagesForRuleObjectsAreRespected(
    ): void {
        $rule = new ValidationValidatorFailingRule();
        $class = ValidationValidatorFailingRule::class;

        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'Taylor'],
            dict['name' => $rule],
            dict[$class => 'my custom message'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('my custom message', $v->messages()->first('name'));

        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'Ryan'],
            dict['name' => $rule],
            dict['name.'.$class => 'my custom message'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('my custom message', $v->messages()->first('name'));

        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => vec['foo', 'bar']],
            dict['name.*' => $rule],
            dict['name.*.'.$class => 'my custom message'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('my custom message', $v->messages()->first('name.0'));
        self::assertSame('my custom message', $v->messages()->first('name.1'));

        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'Ryan'],
            dict['name' => $rule],
            dict[$class => 'my attribute is :attribute'],
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('my attribute is name', $v->messages()->first('name'));
    }

    public function testIfRulesAreSuccessfullyAdded(): void {
        $v = self::validator(
            dict[],
            dict['foo' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        // foo has required rule
        self::assertTrue($v->hasRule('foo', 'Required'));
        // foo doesn't have array rule
        self::assertFalse($v->hasRule('foo', 'Array'));
        // bar doesn't exists
        self::assertFalse($v->hasRule('bar', 'Required'));
    }

    // Symfony's File becomes an UploadedFile.
    public function testValidateArray(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => vec[1, 2, 3]],
            dict['foo' => 'Array'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => new \Illuminate\Http\UploadedFile('/tmp/foo', 'foo')],
            dict['foo' => 'Array'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidateList(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['foo' => vec[1, 2, 3]],
            dict['foo' => 'list'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => new \Illuminate\Http\UploadedFile('/tmp/foo', 'foo')],
            dict['foo' => 'list'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => dict[1 => 1, 2 => 2]],
            dict['foo' => 'list'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => dict['bar' => 'baz']],
            dict['foo' => 'list'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    // Symfony's File becomes an UploadedFile, which is empty without a path.
    public function testValidateRequiredWith(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rules = dict['last' => 'required_with:first'];
        self::assertFalse(
            self::validator(dict['first' => 'Taylor'], $rules, $trans)
                ->passes(),
        );
        self::assertFalse(
            self::validator(
                dict['first' => 'Taylor', 'last' => ''],
                $rules,
                $trans,
            )
                ->passes(),
        );
        self::assertTrue(
            self::validator(dict['first' => ''], $rules, $trans)->passes(),
        );
        self::assertTrue(self::validator(dict[], $rules, $trans)->passes());
        self::assertTrue(
            self::validator(
                dict['first' => 'Taylor', 'last' => 'Otwell'],
                $rules,
                $trans,
            )->passes(),
        );
        $rules = dict['foo' => 'required_with:file'];
        self::assertTrue(
            self::validator(
                dict['file' => self::file(''), 'foo' => ''],
                $rules,
                $trans,
            )->passes(),
        );
        self::assertTrue(
            self::validator(
                dict[
                    'file' => self::file(__FILE__),
                    'foo' => self::file(__FILE__),
                ],
                $rules,
                $trans,
            )->passes(),
        );
        self::assertFalse(
            self::validator(
                dict['file' => self::file(__FILE__), 'foo' => self::file('')],
                $rules,
                $trans,
            )->passes(),
        );
    }

    public function testValidateRequiredWithout(): void {
        $trans = self::getIlluminateArrayTranslator();
        $rules = dict['last' => 'required_without:first'];
        self::assertTrue(
            self::validator(dict['first' => 'Taylor'], $rules, $trans)
                ->passes(),
        );
        self::assertTrue(
            self::validator(
                dict['first' => 'Taylor', 'last' => ''],
                $rules,
                $trans,
            )
                ->passes(),
        );
        self::assertFalse(
            self::validator(dict['first' => ''], $rules, $trans)->passes(),
        );
        self::assertFalse(self::validator(dict[], $rules, $trans)->passes());
        self::assertTrue(
            self::validator(
                dict['first' => 'Taylor', 'last' => 'Otwell'],
                $rules,
                $trans,
            )->passes(),
        );
        self::assertTrue(
            self::validator(dict['last' => 'Otwell'], $rules, $trans)->passes(),
        );
        $rules = dict['foo' => 'required_without:file'];
        $cases = vec[
            tuple(dict['file' => self::file('')], false),
            tuple(dict['foo' => self::file('')], false),
            tuple(dict['foo' => self::file(__FILE__)], true),
            tuple(
                dict[
                    'file' => self::file(__FILE__),
                    'foo' => self::file(__FILE__),
                ],
                true,
            ),
            tuple(
                dict['file' => self::file(__FILE__), 'foo' => self::file('')],
                true,
            ),
            tuple(
                dict['file' => self::file(''), 'foo' => self::file(__FILE__)],
                true,
            ),
            tuple(
                dict['file' => self::file(''), 'foo' => self::file('')],
                false,
            ),
        ];
        foreach ($cases as list($data, $passes)) {
            self::assertSame(
                $passes,
                self::validator($data, $rules, $trans)->passes(),
            );
        }
    }

    private static function file(string $path): \Illuminate\Http\UploadedFile {
        return new \Illuminate\Http\UploadedFile($path, '', null, null, true);
    }

    public function testProhibitedRulesAreConsistent(): void {
        $emptyCountable = new ValidationValidatorEmptyCountable();
        $empties = vec['', ' ', null, vec[], $emptyCountable];
        $cases = vec[];
        foreach (
            vec[
                tuple('prohibited', dict[]),
                tuple('prohibited_if:bar,1', dict['bar' => 1]),
                tuple('prohibited_unless:bar,1', dict['bar' => 2]),
            ] as list($rule, $base)
        ) {
            $cases[] = tuple(dict['p' => $rule], $base, true);
            foreach ($empties as $empty) {
                $data = $base;
                $data['p'] = $empty;
                $cases[] = tuple(dict['p' => $rule], $data, true);
            }
            $data = $base;
            $data['p'] = 'foo';
            $cases[] = tuple(dict['p' => $rule], $data, false);
        }
        $cases[] = tuple(
            dict['p' => new \Illuminate\Validation\Rules\ProhibitedIf(true)],
            dict[],
            true,
        );
        foreach ($empties as $empty) {
            $cases[] = tuple(
                dict[
                    'p' => new \Illuminate\Validation\Rules\ProhibitedIf(true),
                ],
                dict['p' => $empty],
                true,
            );
        }
        $cases[] = tuple(
            dict['p' => new \Illuminate\Validation\Rules\ProhibitedIf(true)],
            dict['p' => 'foo'],
            false,
        );
        // prohibits, with "p" values...
        $cases[] = tuple(dict['p' => 'prohibits:bar'], dict[], true);
        foreach ($empties as $empty) {
            $cases[] = tuple(
                dict['p' => 'prohibits:bar'],
                dict['bar' => 2, 'p' => $empty],
                true,
            );
        }
        $cases[] = tuple(
            dict['p' => 'prohibits:bar'],
            dict['bar' => 2, 'p' => 'foo'],
            false,
        );
        // prohibits, with "bar" values...
        $cases[] =
            tuple(dict['p' => 'prohibits:bar'], dict['p' => 'foo'], true);
        foreach ($empties as $empty) {
            $cases[] = tuple(
                dict['p' => 'prohibits:bar'],
                dict['bar' => $empty, 'p' => 'foo'],
                true,
            );
        }
        $cases[] = tuple(
            dict['p' => 'prohibits:bar'],
            dict['bar' => 'foo', 'p' => 'foo'],
            false,
        );

        $trans = self::getIlluminateArrayTranslator();
        foreach ($cases as list($rules, $data, $result)) {
            self::assertSame(
                $result,
                (new Validator($trans, $data, $rules))->passes(),
            );
        }
    }

    // Upstream doubles an UploadedFile whose isValid() is false; a real
    // UploadedFile with an upload error is the same here.
    public function testFailedFileUploads(): void {
        $trans = self::getIlluminateArrayTranslator();
        $failed = () ==> new \Illuminate\Http\UploadedFile(
            __FILE__,
            'photo.php',
            null,
            \UPLOAD_ERR_INI_SIZE,
            true,
        );

        // If file is not successfully uploaded validation should fail with a
        // 'uploaded' error message instead of the original rule.
        $v = self::validator(
            dict['photo' => $failed()],
            dict['photo' => 'Max:10'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertEquals(
            vec['validation.uploaded'],
            $v->errors()->get('photo'),
        );

        // Even "required" will not run if the file failed to upload.
        $v = self::validator(
            dict['photo' => $failed()],
            dict['photo' => 'required'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertEquals(
            vec['validation.uploaded'],
            $v->errors()->get('photo'),
        );

        // It should only fail with that rule if a validation rule implies it's
        // a file. Otherwise it should fail with the regular rule.
        $v = self::validator(
            dict['photo' => $failed()],
            dict['photo' => 'string'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertEquals(
            vec['validation.string'],
            $v->errors()->get('photo'),
        );

        // Validation shouldn't continue if a file failed to upload.
        $v = self::validator(
            dict['photo' => $failed()],
            dict['photo' => 'file|mimes:pdf|min:10'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertEquals(
            vec['validation.uploaded'],
            $v->errors()->get('photo'),
        );
    }

    // Upstream mocks File::getSize(); real files of known sizes stand in:
    // this test file is larger than the PNG fixture.
    private static function comparisonCases(
        string $rule,
        vec<bool> $passes,
    ): void {
        $big = self::file(__FILE__);
        $small = self::file(__DIR__.'/Fixtures/image.png');
        $same = $rule === 'gte' || $rule === 'lte';
        $bound = $rule === 'gte' ? '15' : '10';
        $rhs = $same ? 15 : 10;
        $data = vec[
            tuple(dict['lhs' => 15, 'rhs' => $rhs], 'numeric|'.$rule.':rhs'),
            tuple(
                dict['lhs' => 15, 'rhs' => 'string'],
                'numeric|'.$rule.':rhs',
            ),
            tuple(dict['lhs' => 15.0, 'rhs' => $rhs], 'numeric|'.$rule.':rhs'),
            tuple(dict['lhs' => '15', 'rhs' => $rhs], 'numeric|'.$rule.':rhs'),
            tuple(dict['lhs' => 15], 'numeric|'.$rule.':rhs'),
            tuple(dict['lhs' => 15.0], 'numeric|'.$rule.':'.$bound),
            tuple(dict['lhs' => '15'], 'numeric|'.$rule.':'.$bound),
            tuple(
                dict['lhs' => 'longer string', 'rhs' => 'string'],
                $rule.':rhs',
            ),
            tuple(
                dict['lhs' => vec['string'], 'rhs' => vec[1, 'string']],
                $rule.':rhs',
            ),
            tuple(
                dict['lhs' => $big, 'rhs' => $same ? $big : $small],
                $rule.':rhs',
            ),
            tuple(dict['lhs' => 15], 'numeric|'.$rule.':'.$bound),
        ];
        $trans = self::getIlluminateArrayTranslator();
        foreach ($data as $index => list($values, $rules)) {
            self::assertSame(
                $passes[$index],
                self::validator($values, dict['lhs' => $rules], $trans)
                    ->passes(),
                $rule.' case '.$index,
            );
        }
    }

    public function testGreaterThan(): void {
        self::comparisonCases('gt', vec[
            true,
            false,
            true,
            true,
            false,
            true,
            true,
            true,
            false,
            true,
            true,
        ]);
        $v = self::validator(
            dict['lhs' => 5, 10 => 1],
            dict['lhs' => 'numeric|gt:10'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->fails());
    }

    public function testLessThan(): void {
        self::comparisonCases('lt', vec[
            false,
            false,
            false,
            false,
            false,
            false,
            false,
            false,
            true,
            false,
            false,
        ]);
    }

    public function testGreaterThanOrEqual(): void {
        self::comparisonCases('gte', vec[
            true,
            false,
            true,
            true,
            false,
            true,
            true,
            true,
            false,
            true,
            true,
        ]);
    }

    public function testLessThanOrEqual(): void {
        self::comparisonCases('lte', vec[
            true,
            false,
            true,
            true,
            false,
            false,
            false,
            false,
            true,
            true,
            false,
        ]);
    }

    // The missing* tests: each present value, including an empty Countable,
    // fails with the rule's message.
    private static function missingCases(
        string $rule,
        string $line,
        dict<arraykey, mixed> $context,
        string $message,
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.'.Str\split($rule, ':')[0] => $line],
            'en',
        );
        foreach (
            vec[
                'yes',
                '',
                ' ',
                null,
                vec[],
                new ValidationValidatorEmptyCountable(),
            ] as $value
        ) {
            $data = $context;
            $data['foo'] = $value;
            $v = self::validator($data, dict['foo' => $rule], $trans);
            self::assertFalse($v->passes());
            self::assertSame($message, $v->errors()->first('foo'));
        }
    }

    public function testValidateMissing(): void {
        self::missingCases(
            'missing',
            'The :attribute field must be missing.',
            dict[],
            'The foo field must be missing.',
        );
        $v = self::validator(
            dict['bar' => 'bar'],
            dict['foo' => 'missing'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
    }

    public function testValidateMissingIf(): void {
        $line = 'The :attribute field must be missing when :other is :value.';
        self::missingCases(
            'missing_if:bar,1',
            $line,
            dict['bar' => '1'],
            'The foo field must be missing when bar is 1.',
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.missing_if' => $line], 'en');
        $v = self::validator(
            dict['foo' => 'foo', 'bar' => '2'],
            dict['foo' => 'missing_if:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['bar' => 1, 'baz' => 'should be missing']]],
            dict['foo.*.baz' => 'missing_if:foo.*.bar,1'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The foo.0.baz field must be missing when foo.0.bar is 1.',
            $v->errors()->first('foo.0.baz'),
        );
    }

    public function testValidateMissingUnless(): void {
        $line = 'The :attribute field must be missing unless :other is :value.';
        self::missingCases(
            'missing_unless:bar,1',
            $line,
            dict['bar' => '2'],
            'The foo field must be missing unless bar is 1.',
        );
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.missing_unless' => $line], 'en');
        $v = self::validator(
            dict['foo' => 'foo', 'bar' => '1'],
            dict['foo' => 'missing_unless:bar,1'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['foo' => vec[dict['bar' => 0, 'baz' => 'should be missing']]],
            dict['foo.*.baz' => 'missing_unless:foo.*.bar,1'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The foo.0.baz field must be missing unless foo.0.bar is 1.',
            $v->errors()->first('foo.0.baz'),
        );
    }

    public function testValidateMissingWith(): void {
        $line = 'The :attribute field must be missing when :values is present.';
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.missing_with' => $line], 'en');
        self::assertTrue(
            self::validator(
                dict['bar' => '2'],
                dict['foo' => 'missing_with:baz,bar'],
                $trans,
            )->passes(),
        );
        self::missingCases(
            'missing_with:baz,bar',
            $line,
            dict['bar' => '2'],
            'The foo field must be missing when baz / bar is present.',
        );
        self::assertTrue(
            self::validator(
                dict['foo' => 'foo', 'qux' => '1'],
                dict['foo' => 'missing_with:baz,bar'],
                $trans,
            )->passes(),
        );
        $v = self::validator(
            dict['foo' => vec[dict['bar' => 1, 'baz' => 'should be missing']]],
            dict['foo.*.baz' => 'missing_with:foo.*.bar,foo.*.fred'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The foo.0.baz field must be missing when foo.0.bar / foo.0.fred is present.',
            $v->errors()->first('foo.0.baz'),
        );
    }

    public function testValidateMissingWithAll(): void {
        $line =
            'The :attribute field must be missing when :values are present.';
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.missing_with_all' => $line], 'en');
        self::assertTrue(
            self::validator(
                dict['bar' => '2', 'baz' => '2'],
                dict['foo' => 'missing_with_all:baz,bar'],
                $trans,
            )->passes(),
        );
        self::missingCases(
            'missing_with_all:baz,bar',
            $line,
            dict['bar' => '2', 'baz' => '2'],
            'The foo field must be missing when baz / bar are present.',
        );
        self::assertTrue(
            self::validator(
                dict['foo' => vec[], 'bar' => '2', 'qux' => '2'],
                dict['foo' => 'missing_with_all:baz,bar'],
                $trans,
            )->passes(),
        );
        $v = self::validator(
            dict[
                'foo' => vec[
                    dict['bar' => 1, 'fred' => 2, 'baz' => 'should be missing'],
                ],
            ],
            dict['foo.*.baz' => 'missing_with_all:foo.*.bar,foo.*.fred'],
            $trans,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The foo.0.baz field must be missing when foo.0.bar / foo.0.fred are present.',
            $v->errors()->first('foo.0.baz'),
        );
    }

    public function testValidateJson(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple('aslksd', false),
                tuple('[]', true),
                tuple('{"name":"John","age":"34"}', true),
                tuple(vec['array'], false),
                tuple(null, false),
                tuple(new ValidationValidatorStringable('[]'), true),
            ] as list($value, $passes)
        ) {
            self::assertSame(
                $passes,
                self::validator(
                    dict['foo' => $value],
                    dict['foo' => 'json'],
                    $trans,
                )
                    ->passes(),
            );
        }
    }

    // Upstream mocks File::getSize(); a temporary file of that many bytes
    // stands in.
    private static function sizedFile(
        int $bytes,
    ): \Illuminate\Http\UploadedFile {
        $path = \sys_get_temp_dir().'/validator-size-'.$bytes.'-'.\getmypid();
        \file_put_contents($path, Str\repeat('x', $bytes));
        return new \Illuminate\Http\UploadedFile(
            $path,
            'photo.txt',
            null,
            null,
            true,
        );
    }

    public function testValidateSize(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple('asdad', 'Size:3', false),
                tuple('anc', 'Size:3', true),
                tuple('123', 'Numeric|Size:3', false),
                tuple('3', 'Numeric|Size:3', true),
                tuple('123', 'Decimal:0|Size:3', false),
                tuple('3', 'Decimal:0|Size:3', true),
                tuple('123', 'Integer|Size:3', false),
                tuple('3', 'Integer|Size:3', true),
                tuple(vec[1, 2, 3], 'Array|Size:3', true),
                tuple(vec[1, 2, 3], 'Array|Size:4', false),
                tuple(self::sizedFile(3072), 'Size:3', true),
                tuple(self::sizedFile(4072), 'Size:3', false),
            ] as list($value, $rules, $passes)
        ) {
            self::assertSame(
                $passes,
                self::validator(
                    dict['foo' => $value],
                    dict['foo' => $rules],
                    $trans,
                )
                    ->passes(),
            );
        }
    }

    public function testValidateBetween(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple('asdad', 'Between:3,4', false),
                tuple('anc', 'Between:3,5', true),
                tuple('ancf', 'Between:3,5', true),
                tuple('ancfs', 'Between:3,5', true),
                tuple('123', 'Numeric|Between:50,100', false),
                // inclusive on min
                tuple('123', 'Numeric|Between:123,200', true),
                // inclusive on max
                tuple('123', 'Numeric|Between:0,123', true),
                // can work with float
                tuple('0.02', 'Numeric|Between:0.01,0.02', true),
                tuple('0.02', 'Numeric|Between:0.01,0.03', true),
                tuple('0.001', 'Numeric|Between:0.01,0.03', false),
                tuple('3', 'Numeric|Between:1,5', true),
                tuple(vec[1, 2, 3], 'Array|Between:1,5', true),
                tuple(vec[1, 2, 3], 'Array|Between:1,2', false),
                tuple(self::sizedFile(3072), 'Between:1,5', true),
                tuple(self::sizedFile(4072), 'Between:1,2', false),
            ] as list($value, $rules, $passes)
        ) {
            self::assertSame(
                $passes,
                self::validator(
                    dict['foo' => $value],
                    dict['foo' => $rules],
                    $trans,
                )
                    ->passes(),
            );
        }
    }

    // multipleOfDataProvider, inlined.
    public function testValidateMultipleOf(): void {
        $cases = vec[
            tuple(0, 0, false),
            tuple(0, 10, true),
            tuple(10, 0, false),
            tuple(0, 10.1, true),
            tuple(10.1, 0, false),
            tuple(0, -10, true),
            tuple(-10, 0, false),
            tuple(0, -10.1, true),
            tuple(-10.1, 0, false),
            tuple(10, 10, true),
            tuple(10, 5, true),
            tuple(10, 4, false),
            tuple(20, 10, true),
            tuple(5, 10, false),
            tuple(10, -5, true),
            tuple(10, -4, false),
            tuple(-20, 10, true),
            tuple(-5, 10, false),
            tuple(-10, -10, true),
            tuple(-10, -5, true),
            tuple(-10, -4, false),
            tuple(-20, -10, true),
            tuple(-5, -10, false),
            tuple(10, 10.0, true),
            tuple(10, 5.0, true),
            tuple(10, 4.0, false),
            tuple(20.0, 10, true),
            tuple(5.0, 10, false),
            tuple(10.0, -10.0, true),
            tuple(10, -5.0, true),
            tuple(10, -4.0, false),
            tuple(-20.0, 10, true),
            tuple(-5.0, 10, false),
            tuple(-10, 5.0, true),
            tuple(-10, 4.0, false),
            tuple(20.0, -10, true),
            tuple(5.0, -10, false),
            tuple(10.5, 10.5, true),
            tuple(10.5, 0.5, true),
            tuple(10.5, 0.3, true),
            tuple(31.5, 10.5, true),
            tuple(31.6, 10.5, false),
            tuple(10.5, -0.5, true),
            tuple(10.5, -0.3, true),
            tuple(-31.5, 10.5, true),
            tuple(-31.6, 10.5, false),
            tuple(-10.5, -10.5, true),
            tuple(-10.5, -0.5, true),
            tuple(-10.5, -0.3, true),
            tuple(-31.5, -10.5, true),
            tuple(-31.6, -10.5, false),
            tuple(2, .1, true),
            tuple(.75, .05, true),
            tuple(.9, .3, true),
            tuple('foo', 1, false),
            tuple(1, 'foo', false),
            tuple('foo', 'foo', false),
            tuple(1, '', false),
            tuple(1, null, false),
        ];
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.multiple_of' =>
                    'The :attribute must be a multiple of :value',
            ],
            'en',
        );
        foreach ($cases as list($input, $allowed, $passes)) {
            $allowed = (string)$allowed;
            $v = self::validator(
                dict['foo' => $input],
                dict['foo' => 'multiple_of:'.$allowed],
                $trans,
            );
            self::assertSame($passes, $v->passes(), $allowed);
            if ($v->fails()) {
                self::assertSame(
                    'The foo must be a multiple of '.$allowed,
                    $v->messages()->first('foo'),
                );
            } else {
                self::assertSame('', $v->messages()->first('foo'));
            }
        }
    }

    public function testProperMessagesAreReturnedForSizes(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.min.numeric' => 'numeric',
                'validation.size.string' => 'string',
                'validation.max.file' => 'file',
            ],
            'en',
        );
        $v = self::validator(
            dict['name' => '3'],
            dict['name' => 'Numeric|Min:5'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('numeric', $v->messages()->first('name'));
        $v = self::validator(
            dict['name' => 'asasdfadsfd'],
            dict['name' => 'Size:2'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('string', $v->messages()->first('name'));
        $v = self::validator(
            dict['photo' => self::sizedFile(4072)],
            dict['photo' => 'Max:3'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('file', $v->messages()->first('photo'));
    }

    // The four comparison placeholder tests; Laravel's assertEquals(4, ...)
    // compares the message string loosely, so '4' here.
    private static function comparisonPlaceholders(string $rule): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.'.$rule.'.numeric' => ':value',
                'validation.'.$rule.'.string' => ':value',
                'validation.'.$rule.'.file' => ':value',
                'validation.'.$rule.'.array' => ':value',
            ],
            'en',
        );
        $greater = $rule === 'gt' || $rule === 'gte';
        $other = $greater ? 'more' : 'less';
        $cases = $greater
            ? vec[
                tuple(dict['items' => '3'], 'gt:4', '4'),
                tuple(dict['items' => 3, 'more' => 5], 'numeric|gt:more', '5'),
                tuple(
                    dict['items' => 'abc', 'more' => 'abcde'],
                    'gt:more',
                    '5',
                ),
                tuple(
                    dict['items' => vec[1, 2, 3], 'more' => vec[0, 1, 2, 3]],
                    'gt:more',
                    '4',
                ),
            ]
            : vec[
                tuple(dict['items' => '3'], 'lt:2', '2'),
                tuple(dict['items' => 3, 'less' => 2], 'numeric|lt:less', '2'),
                tuple(dict['items' => 'abc', 'less' => 'ab'], 'lt:less', '2'),
                tuple(
                    dict['items' => vec[1, 2, 3], 'less' => vec[0, 1]],
                    'lt:less',
                    '2',
                ),
            ];
        foreach ($cases as list($data, $rules, $expected)) {
            $rules = Str\replace($rules, $greater ? 'gt:' : 'lt:', $rule.':');
            $v = self::validator($data, dict['items' => $rules], $trans);
            self::assertFalse($v->passes());
            self::assertSame($expected, $v->messages()->first('items'));
        }

        $names = dict['min' => 'minimum value', 'max' => 'maximum value'];
        $v = $greater
            ? self::validator(
                dict['max' => 10],
                dict['min' => 'numeric', 'max' => 'numeric|'.$rule.':min'],
                $trans,
                dict[],
                $names,
            )
            : self::validator(
                dict['min' => 1],
                dict['min' => 'numeric|'.$rule.':max', 'max' => 'numeric'],
                $trans,
                dict[],
                $names,
            );
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame(
            $greater ? 'minimum value' : 'maximum value',
            $v->messages()->first($greater ? 'max' : 'min'),
        );

        $v = self::validator(
            dict[
                'photo' => self::sizedFile(4072),
                $other => self::sizedFile($greater ? 5120 : 2048),
            ],
            dict['photo' => 'file|'.$rule.':'.$other],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertSame($greater ? '5' : '2', $v->messages()->first('photo'));
    }

    public function testValidateGtPlaceHolderIsReplacedProperly(): void {
        self::comparisonPlaceholders('gt');
    }

    public function testValidateLtPlaceHolderIsReplacedProperly(): void {
        self::comparisonPlaceholders('lt');
    }

    public function testValidateGtePlaceHolderIsReplacedProperly(): void {
        self::comparisonPlaceholders('gte');
    }

    public function testValidateLtePlaceHolderIsReplacedProperly(): void {
        self::comparisonPlaceholders('lte');
    }

    private static function comparisonMessages(
        string $rule,
        vec<string> $lines,
        vec<string> $expected,
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $types = vec['numeric', 'string', 'file', 'array'];
        $translations = dict[];
        foreach ($types as $index => $type) {
            $translations['validation.'.$rule.'.'.$type] = $lines[$index];
        }
        $trans->addLines($translations, 'en');
        $greater = $rule === 'gt' || $rule === 'gte';
        $v = self::validator(
            dict[
                'numeric' => 7,
                'string' => 'abcd',
                'file' => self::sizedFile(8919),
                'array' => vec[1, 2, 3],
                'other_numeric' => $greater ? 10 : 5,
                'other_string' => $greater ? 'abcde' : 'abc',
                'other_file' => self::sizedFile($greater ? 9216 : 8192),
                'other_array' => $greater ? vec[1, 2, 3, 4] : vec[1, 2],
            ],
            dict[
                'numeric' => $rule.':other_numeric',
                'string' => $rule.':other_string',
                'file' => $rule.':other_file',
                'array' => 'array|'.$rule.':other_array',
            ],
            $trans,
        );
        self::assertFalse($v->passes());
        foreach ($types as $index => $type) {
            self::assertSame($expected[$index], $v->messages()->first($type));
        }
    }

    public function testValidateGtMessagesAreCorrect(): void {
        self::comparisonMessages(
            'gt',
            vec[
                'The :attribute field must be greater than :value.',
                'The :attribute field must be greater than :value characters.',
                'The :attribute field must be greater than :value kilobytes.',
                'The :attribute field must have more than :value items.',
            ],
            vec[
                'The numeric field must be greater than 10.',
                'The string field must be greater than 5 characters.',
                'The file field must be greater than 9 kilobytes.',
                'The array field must have more than 4 items.',
            ],
        );
    }

    public function testValidateGteMessagesAreCorrect(): void {
        self::comparisonMessages(
            'gte',
            vec[
                'The :attribute field must be greater than or equal to :value.',
                'The :attribute field must be greater than or equal to :value characters.',
                'The :attribute field must be greater than or equal to :value kilobytes.',
                'The :attribute field must have :value items or more.',
            ],
            vec[
                'The numeric field must be greater than or equal to 10.',
                'The string field must be greater than or equal to 5 characters.',
                'The file field must be greater than or equal to 9 kilobytes.',
                'The array field must have 4 items or more.',
            ],
        );
    }

    public function testValidateLtMessagesAreCorrect(): void {
        self::comparisonMessages(
            'lt',
            vec[
                'The :attribute field must be less than :value.',
                'The :attribute field must be less than :value characters.',
                'The :attribute field must be less than :value kilobytes.',
                'The :attribute field must have less than :value items.',
            ],
            vec[
                'The numeric field must be less than 5.',
                'The string field must be less than 3 characters.',
                'The file field must be less than 8 kilobytes.',
                'The array field must have less than 2 items.',
            ],
        );
    }

    public function testValidateLteMessagesAreCorrect(): void {
        self::comparisonMessages(
            'lte',
            vec[
                'The :attribute field must be less than or equal to :value.',
                'The :attribute field must be less than or equal to :value characters.',
                'The :attribute field must be less than or equal to :value kilobytes.',
                'The :attribute field must not have more than :value items.',
            ],
            vec[
                'The numeric field must be less than or equal to 5.',
                'The string field must be less than or equal to 3 characters.',
                'The file field must be less than or equal to 8 kilobytes.',
                'The array field must not have more than 2 items.',
            ],
        );
    }

    // validUrls, inlined.
    public function testValidateUrlWithValidUrls(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                'aaa://fully.qualified.domain/path',
                'aaas://fully.qualified.domain/path',
                'about://fully.qualified.domain/path',
                'acap://fully.qualified.domain/path',
                'acct://fully.qualified.domain/path',
                'acr://fully.qualified.domain/path',
                'adiumxtra://fully.qualified.domain/path',
                'afp://fully.qualified.domain/path',
                'afs://fully.qualified.domain/path',
                'aim://fully.qualified.domain/path',
                'apt://fully.qualified.domain/path',
                'attachment://fully.qualified.domain/path',
                'aw://fully.qualified.domain/path',
                'barion://fully.qualified.domain/path',
                'beshare://fully.qualified.domain/path',
                'bitcoin://fully.qualified.domain/path',
                'blob://fully.qualified.domain/path',
                'bolo://fully.qualified.domain/path',
                'callto://fully.qualified.domain/path',
                'cap://fully.qualified.domain/path',
                'chrome://fully.qualified.domain/path',
                'chrome-extension://fully.qualified.domain/path',
                'cid://fully.qualified.domain/path',
                'coap://fully.qualified.domain/path',
                'coaps://fully.qualified.domain/path',
                'com-eventbrite-attendee://fully.qualified.domain/path',
                'content://fully.qualified.domain/path',
                'crid://fully.qualified.domain/path',
                'cvs://fully.qualified.domain/path',
                'data://fully.qualified.domain/path',
                'dav://fully.qualified.domain/path',
                'dict://fully.qualified.domain/path',
                'dlna-playcontainer://fully.qualified.domain/path',
                'dlna-playsingle://fully.qualified.domain/path',
                'dns://fully.qualified.domain/path',
                'dntp://fully.qualified.domain/path',
                'dtn://fully.qualified.domain/path',
                'dvb://fully.qualified.domain/path',
                'ed2k://fully.qualified.domain/path',
                'example://fully.qualified.domain/path',
                'facetime://fully.qualified.domain/path',
                'fax://fully.qualified.domain/path',
                'feed://fully.qualified.domain/path',
                'feedready://fully.qualified.domain/path',
                'file://fully.qualified.domain/path',
                'filesystem://fully.qualified.domain/path',
                'finger://fully.qualified.domain/path',
                'fish://fully.qualified.domain/path',
                'ftp://fully.qualified.domain/path',
                'geo://fully.qualified.domain/path',
                'gg://fully.qualified.domain/path',
                'git://fully.qualified.domain/path',
                'gizmoproject://fully.qualified.domain/path',
                'go://fully.qualified.domain/path',
                'gopher://fully.qualified.domain/path',
                'gtalk://fully.qualified.domain/path',
                'h323://fully.qualified.domain/path',
                'ham://fully.qualified.domain/path',
                'hcp://fully.qualified.domain/path',
                'http://fully.qualified.domain/path',
                'https://fully.qualified.domain/path',
                'iax://fully.qualified.domain/path',
                'icap://fully.qualified.domain/path',
                'icon://fully.qualified.domain/path',
                'im://fully.qualified.domain/path',
                'imap://fully.qualified.domain/path',
                'info://fully.qualified.domain/path',
                'iotdisco://fully.qualified.domain/path',
                'ipn://fully.qualified.domain/path',
                'ipp://fully.qualified.domain/path',
                'ipps://fully.qualified.domain/path',
                'irc://fully.qualified.domain/path',
                'irc6://fully.qualified.domain/path',
                'ircs://fully.qualified.domain/path',
                'iris://fully.qualified.domain/path',
                'iris.beep://fully.qualified.domain/path',
                'iris.lwz://fully.qualified.domain/path',
                'iris.xpc://fully.qualified.domain/path',
                'iris.xpcs://fully.qualified.domain/path',
                'itms://fully.qualified.domain/path',
                'jabber://fully.qualified.domain/path',
                'jar://fully.qualified.domain/path',
                'jms://fully.qualified.domain/path',
                'keyparc://fully.qualified.domain/path',
                'lastfm://fully.qualified.domain/path',
                'ldap://fully.qualified.domain/path',
                'ldaps://fully.qualified.domain/path',
                'magnet://fully.qualified.domain/path',
                'mailserver://fully.qualified.domain/path',
                'mailto://fully.qualified.domain/path',
                'maps://fully.qualified.domain/path',
                'market://fully.qualified.domain/path',
                'message://fully.qualified.domain/path',
                'mid://fully.qualified.domain/path',
                'mms://fully.qualified.domain/path',
                'modem://fully.qualified.domain/path',
                'ms-help://fully.qualified.domain/path',
                'ms-settings://fully.qualified.domain/path',
                'ms-settings-airplanemode://fully.qualified.domain/path',
                'ms-settings-bluetooth://fully.qualified.domain/path',
                'ms-settings-camera://fully.qualified.domain/path',
                'ms-settings-cellular://fully.qualified.domain/path',
                'ms-settings-cloudstorage://fully.qualified.domain/path',
                'ms-settings-emailandaccounts://fully.qualified.domain/path',
                'ms-settings-language://fully.qualified.domain/path',
                'ms-settings-location://fully.qualified.domain/path',
                'ms-settings-lock://fully.qualified.domain/path',
                'ms-settings-nfctransactions://fully.qualified.domain/path',
                'ms-settings-notifications://fully.qualified.domain/path',
                'ms-settings-power://fully.qualified.domain/path',
                'ms-settings-privacy://fully.qualified.domain/path',
                'ms-settings-proximity://fully.qualified.domain/path',
                'ms-settings-screenrotation://fully.qualified.domain/path',
                'ms-settings-wifi://fully.qualified.domain/path',
                'ms-settings-workplace://fully.qualified.domain/path',
                'msnim://fully.qualified.domain/path',
                'msrp://fully.qualified.domain/path',
                'msrps://fully.qualified.domain/path',
                'mtqp://fully.qualified.domain/path',
                'mumble://fully.qualified.domain/path',
                'mupdate://fully.qualified.domain/path',
                'mvn://fully.qualified.domain/path',
                'news://fully.qualified.domain/path',
                'nfs://fully.qualified.domain/path',
                'ni://fully.qualified.domain/path',
                'nih://fully.qualified.domain/path',
                'nntp://fully.qualified.domain/path',
                'notes://fully.qualified.domain/path',
                'oid://fully.qualified.domain/path',
                'opaquelocktoken://fully.qualified.domain/path',
                'pack://fully.qualified.domain/path',
                'palm://fully.qualified.domain/path',
                'paparazzi://fully.qualified.domain/path',
                'pkcs11://fully.qualified.domain/path',
                'platform://fully.qualified.domain/path',
                'pop://fully.qualified.domain/path',
                'pres://fully.qualified.domain/path',
                'prospero://fully.qualified.domain/path',
                'proxy://fully.qualified.domain/path',
                'psyc://fully.qualified.domain/path',
                'query://fully.qualified.domain/path',
                'redis://fully.qualified.domain/path',
                'rediss://fully.qualified.domain/path',
                'reload://fully.qualified.domain/path',
                'res://fully.qualified.domain/path',
                'resource://fully.qualified.domain/path',
                'rmi://fully.qualified.domain/path',
                'rsync://fully.qualified.domain/path',
                'rtmfp://fully.qualified.domain/path',
                'rtmp://fully.qualified.domain/path',
                'rtsp://fully.qualified.domain/path',
                'rtsps://fully.qualified.domain/path',
                'rtspu://fully.qualified.domain/path',
                's3://fully.qualified.domain/path',
                'secondlife://fully.qualified.domain/path',
                'service://fully.qualified.domain/path',
                'session://fully.qualified.domain/path',
                'sftp://fully.qualified.domain/path',
                'sgn://fully.qualified.domain/path',
                'shttp://fully.qualified.domain/path',
                'sieve://fully.qualified.domain/path',
                'sip://fully.qualified.domain/path',
                'sips://fully.qualified.domain/path',
                'skype://fully.qualified.domain/path',
                'smb://fully.qualified.domain/path',
                'sms://fully.qualified.domain/path',
                'smtp://fully.qualified.domain/path',
                'snews://fully.qualified.domain/path',
                'snmp://fully.qualified.domain/path',
                'soap.beep://fully.qualified.domain/path',
                'soap.beeps://fully.qualified.domain/path',
                'soldat://fully.qualified.domain/path',
                'spotify://fully.qualified.domain/path',
                'ssh://fully.qualified.domain/path',
                'steam://fully.qualified.domain/path',
                'stun://fully.qualified.domain/path',
                'stuns://fully.qualified.domain/path',
                'submit://fully.qualified.domain/path',
                'svn://fully.qualified.domain/path',
                'tag://fully.qualified.domain/path',
                'teamspeak://fully.qualified.domain/path',
                'tel://fully.qualified.domain/path',
                'teliaeid://fully.qualified.domain/path',
                'telnet://fully.qualified.domain/path',
                'tftp://fully.qualified.domain/path',
                'things://fully.qualified.domain/path',
                'thismessage://fully.qualified.domain/path',
                'tip://fully.qualified.domain/path',
                'tn3270://fully.qualified.domain/path',
                'turn://fully.qualified.domain/path',
                'turns://fully.qualified.domain/path',
                'tv://fully.qualified.domain/path',
                'udp://fully.qualified.domain/path',
                'unreal://fully.qualified.domain/path',
                'urn://fully.qualified.domain/path',
                'ut2004://fully.qualified.domain/path',
                'vemmi://fully.qualified.domain/path',
                'ventrilo://fully.qualified.domain/path',
                'videotex://fully.qualified.domain/path',
                'view-source://fully.qualified.domain/path',
                'wais://fully.qualified.domain/path',
                'webcal://fully.qualified.domain/path',
                'ws://fully.qualified.domain/path',
                'wss://fully.qualified.domain/path',
                'wtai://fully.qualified.domain/path',
                'wyciwyg://fully.qualified.domain/path',
                'xcon://fully.qualified.domain/path',
                'xcon-userid://fully.qualified.domain/path',
                'xfire://fully.qualified.domain/path',
                'xmlrpc.beep://fully.qualified.domain/path',
                'xmlrpc.beeps://fully.qualified.domain/path',
                'xmpp://fully.qualified.domain/path',
                'xri://fully.qualified.domain/path',
                'ymsgr://fully.qualified.domain/path',
                'z39.50://fully.qualified.domain/path',
                'z39.50r://fully.qualified.domain/path',
                'z39.50s://fully.qualified.domain/path',
                'http://a.pl',
                'http://localhost/url.php',
                'http://local.dev',
                'http://google.com',
                'http://www.google.com',
                'http://goog_le.com',
                'https://google.com',
                'http://illuminate.dev',
                'http://localhost',
                'https://laravel.com/?',
                'http://президент.рф/',
                'http://스타벅스코리아.com',
                'http://xn--d1abbgf6aiiy.xn--p1ai/',
                'https://laravel.com?',
                'https://laravel.com?q=1',
                'https://laravel.com/?q=1',
                'https://laravel.com#',
                'https://laravel.com#fragment',
                'https://laravel.com/#fragment',
                'https://domain1',
                'https://domain12/',
                'https://domain12#fragment',
                'https://domain1/path',
                'https://domain.com/path/%2528failed%2526?param=1#fragment',
            ] as $validUrl
        ) {
            $v = self::validator(
                dict['x' => $validUrl],
                dict['x' => 'Url'],
                $trans,
            );
            self::assertTrue($v->passes(), $validUrl);
        }
    }

    // invalidUrls, inlined.
    public function testValidateUrlWithInvalidUrls(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                'aslsdlks',
                'google.com',
                '://google.com',
                'http ://google.com',
                'http:/google.com',
                'http://google.com::aa',
                'http://google.com:aa',
                'http://127.0.0.1:aa',
                'http://[::1',
                'foo://bar',
                'javascript://test%0Aalert(321)',
            ] as $invalidUrl
        ) {
            $v = self::validator(
                dict['x' => $invalidUrl],
                dict['x' => 'Url'],
                $trans,
            );
            self::assertFalse($v->passes(), $invalidUrl);
        }
    }

    // activeUrlDataProvider, inlined.
    public function testValidateActiveUrl(): void {
        Validator::fakeDnsLookups();
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple(dict['x' => 'aslsdlks'], false),
                tuple(dict['x' => 'fdsfs', 0 => 'fdsfds'], false),
                tuple(dict['x' => 'http://google.com'], true),
                tuple(dict['x' => 'http://www.google.com'], true),
                tuple(dict['x' => 'http://www.google.com/about'], true),
            ] as list($data, $outcome)
        ) {
            $v = self::validator($data, dict['x' => 'active_url'], $trans);
            self::assertSame($outcome, $v->passes());
        }
        Validator::flushState();
    }

    public function testValidateActiveUrlWithFakedDnsLookups(): void {
        Validator::fakeDnsLookups();
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple('https://this-domain-does-not-exist.invalid', true),
                tuple('aslsdlks', false),
                tuple(vec['not-a-string'], false),
                tuple('http://foo..com', false),
                tuple('http://127.0.0.1', false),
            ] as list($value, $outcome)
        ) {
            $v = self::validator(
                dict['x' => $value],
                dict['x' => 'active_url'],
                $trans,
            );
            self::assertSame($outcome, $v->passes());
        }
        Validator::flushState();
    }

    public function testValidateEmailWithDnsCheckWithFakedDnsLookups(): void {
        Validator::fakeDnsLookups();
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple(
                    'taylor@this-domain-does-not-exist.com',
                    'email:dns',
                    true,
                ),
                tuple(
                    'taylor@this-domain-does-not-exist.com',
                    'email:rfc,dns',
                    true,
                ),
                tuple('not-an-email', 'email:dns', false),
                tuple('.invalid@gmail.com', 'email:dns', true),
                tuple(
                    'taylor@this-domain-does-not-exist.invalid',
                    'email:dns',
                    false,
                ),
            ] as list($value, $rule, $outcome)
        ) {
            $v = self::validator(
                dict['x' => $value],
                dict['x' => $rule],
                $trans,
            );
            self::assertSame($outcome, $v->passes(), $value.' '.$rule);
        }
        Validator::flushState();
    }

    // Upstream stubs guessExtension() as jpeg; the PNG fixture with a .php
    // client name is the same image with a PHP extension.
    public function testValidateImageDoesNotAllowPhpExtensionsOnImageMime(
    ): void {
        $file = new \Illuminate\Http\UploadedFile(
            __DIR__.'/Fixtures/image.png',
            'image.php',
            null,
            null,
            true,
        );
        $v = self::validator(
            dict['x' => $file],
            dict['x' => 'image'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertFalse($v->passes());
    }

    // Symfony's File entries become UploadedFiles.
    public function testValidateImageDimensions(): void {
        $trans = self::getIlluminateArrayTranslator();
        $fixture = (string $name, ?string $mime = null, string $client = '') ==>
            new \Illuminate\Http\UploadedFile(
                __DIR__.'/Fixtures/'.$name,
                $client,
                $mime,
                null,
                true,
            );
        $check = (
            mixed $value,
            \Illuminate\Validation\RuleSet $rules,
            bool $passes,
        ) ==> {
            $v =
                new Validator($trans, dict['x' => $value], dict['x' => $rules]);
            self::assertSame(
                $passes,
                $v->passes(),
                $rules is string ? $rules : 'rule object',
            );
        };

        $check('file', 'dimensions', false);
        // Knowing that demo image.png has width = 3 and height = 2
        $image = $fixture('image.png');
        foreach (
            vec[
                tuple('dimensions:min_width=1', true),
                tuple('dimensions:min_width=5', false),
                tuple('dimensions:max_width=10', true),
                tuple('dimensions:max_width=1', false),
                tuple('dimensions:min_height=1', true),
                tuple('dimensions:min_height=5', false),
                tuple('dimensions:max_height=10', true),
                tuple('dimensions:max_height=1', false),
                tuple('dimensions:width=3', true),
                tuple('dimensions:height=2', true),
                tuple('dimensions:min_height=2,ratio=3/2', true),
                tuple('dimensions:ratio=1.5', true),
                tuple('dimensions:ratio=1/1', false),
                tuple('dimensions:ratio=1', false),
                // for min_ratio
                tuple('dimensions:min_ratio=1/2', true),
                // for max_ratio
                tuple('dimensions:max_ratio=2/5', false),
            ] as list($rule, $passes)
        ) {
            $check($image, $rule, $passes);
        }

        // Knowing that demo image2.png has width = 4 and height = 2
        // Ensure validation doesn't erroneously fail when ratio has no fractional part
        $check($fixture('image2.png'), 'dimensions:ratio=2/1', true);

        // This test fails without suppressing warnings on getimagesize() due to a read error.
        $check($fixture('empty.png'), 'dimensions:min_width=1', false);

        // Knowing that demo image3.png has width = 7 and height = 10
        $check($fixture('image3.png'), 'dimensions:ratio=2/3', true);

        // Ensure svg images fail unless svg is explicitly allowed for the attribute
        $svgFiles = vec[
            $fixture('image.svg', 'image/svg+xml'),
            $fixture('image2.svg', 'image/svg'),
        ];
        foreach ($svgFiles as $svgFile) {
            $check($svgFile, 'dimensions:max_width=1,max_height=1', false);
            $check(
                $svgFile,
                'image|dimensions:max_width=1,max_height=1',
                false,
            );
            $check(
                $svgFile,
                'mimes:png,jpg|dimensions:max_width=1,max_height=1',
                false,
            );
            $check(
                $svgFile,
                'mimetypes:image/svg+xml,image/svg|dimensions:max_width=1,max_height=1',
                true,
            );
            $check(
                $svgFile,
                vec[
                    'dimensions:max_width=1,max_height=1',
                    'mimetypes:image/svg+xml,image/svg',
                ],
                true,
            );
            $check(
                $svgFile,
                \Illuminate\Validation\Rule::dimensions()->maxWidth(1)
                    ->maxHeight(1),
                false,
            );
        }

        // Ensure svg files detected as image/svg+xml pass when svg is allowed by a sibling rule
        $svgXml = $fixture('image.svg', 'image/svg+xml', 'image.svg');
        $check(
            $svgXml,
            'image:allow_svg|dimensions:max_width=1,max_height=1',
            true,
        );
        $check(
            $svgXml,
            'mimes:png,svg|dimensions:max_width=1,max_height=1',
            true,
        );

        // Ensure raster images are still checked when svg is allowed
        $check($image, 'image:allow_svg|dimensions:max_width=1', false);
        $check($image, 'image:allow_svg|dimensions:max_width=10', true);

        // Knowing that demo image4.png has width = 64 and height = 65
        $image4 = $fixture('image4.png');
        $check($image4, 'dimensions:ratio=1', false);
        // evaluates to (64 / 65) > (1 / 1.0) which is true/fails
        $check($image4, 'dimensions:min_ratio=1', false);
        // evaluates to (64 / 65) > (1 / 1.0) which is false/passes
        $check($image4, 'dimensions:max_ratio=1', true);

        // Knowing that demo image5.png has width = 1366 and height = 768
        $check($fixture('image5.png'), 'dimensions:ratio=16/9', true);
    }

    // Upstream mocks guessExtension(), getClientOriginalExtension() and
    // getMimeType(); here a temporary file starts with the magic bytes of
    // the format and carries the client name, so the same values are
    // detected.
    private static function magicFile(
        string $format,
        string $clientName = '',
    ): \Illuminate\Http\UploadedFile {
        $bytes = dict[
            'jpeg' =>
                "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9",
            'gif' =>
                "GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xFF\xFF\xFF!\xF9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;",
            'bmp' =>
                "BM:\x00\x00\x00\x00\x00\x00\x006\x00\x00\x00(\x00\x00\x00\x01\x00\x00\x00\x01\x00\x00\x00\x01\x00\x18\x00\x00\x00\x00\x00\x04\x00\x00\x00\x13\x0B\x00\x00\x13\x0B\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xFF\x00",
            'pdf' => "%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n",
            'php' => "<?php\necho 'hello';\n",
            'text' => "hello world\n",
        ][$format];
        $path = \sys_get_temp_dir().'/validator-magic-'.$format.'-'.\getmypid();
        \file_put_contents($path, $bytes);
        return new \Illuminate\Http\UploadedFile(
            $path,
            $clientName,
            null,
            null,
            true,
        );
    }

    // The webp case is left out: HHVM's bundled libmagic does not detect
    // WebP.
    public function testValidateImage(): void {
        $trans = self::getIlluminateArrayTranslator();
        $svg = new \Illuminate\Http\UploadedFile(
            __DIR__.'/Fixtures/image.svg',
            'image.svg',
            null,
            null,
            true,
        );
        foreach (
            vec[
                tuple(self::magicFile('php', 'x.php'), 'image', false),
                tuple(self::magicFile('jpeg', 'x.jpeg'), 'image', true),
                tuple(self::magicFile('jpeg', 'x.jpg'), 'image', true),
                tuple(self::magicFile('gif', 'x.gif'), 'image', true),
                tuple(self::magicFile('bmp', 'x.bmp'), 'image', true),
                tuple(self::file(__DIR__.'/Fixtures/image.png'), 'image', true),
                tuple($svg, 'image', false),
                tuple($svg, 'image:allow_svg', true),
                tuple(self::magicFile('jpeg', 'x.jpg'), 'Image', true),
            ] as list($file, $rule, $passes)
        ) {
            $v =
                self::validator(dict['x' => $file], dict['x' => $rule], $trans);
            self::assertSame(
                $passes,
                $v->passes(),
                $file->getClientOriginalName().' '.$rule,
            );
        }
    }

    public function testValidateMimetypes(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => self::magicFile('text', 'x.rtf')],
            dict['x' => 'mimetypes:text/*'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => self::magicFile('pdf', 'x.pdf')],
            dict['x' => 'mimetypes:text/rtf'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => self::magicFile('jpeg', 'x.jpg')],
            dict['x' => 'mimetypes:image/jpeg'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidateMime(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => self::magicFile('pdf', 'x.pdf')],
            dict['x' => 'mimes:pdf'],
            $trans,
        );
        self::assertTrue($v->passes());
        $invalid = new \Illuminate\Http\UploadedFile(
            self::magicFile('pdf')->path(),
            'x.pdf',
            null,
            \UPLOAD_ERR_PARTIAL,
            true,
        );
        $v = self::validator(
            dict['x' => $invalid],
            dict['x' => 'mimes:pdf'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => self::magicFile('jpeg', 'x.jpg')],
            dict['x' => 'mimes:jpeg'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['x' => self::magicFile('jpeg', 'x.jpeg')],
            dict['x' => 'mimes:jpg'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidateExtension(): void {
        $trans = self::getIlluminateArrayTranslator();
        $named = (string $name) ==> new \Illuminate\Http\UploadedFile(
            __FILE__,
            $name,
            null,
            null,
            true,
        );
        foreach (
            vec[
                tuple('x.pdf', 'extensions:pdf', true),
                tuple('x.jpg', 'extensions:jpg', true),
                tuple('x.jpg', 'extensions:jpeg,jpg', true),
                tuple('x.jpg', 'extensions:jpeg', false),
            ] as list($name, $rule, $passes)
        ) {
            $v = self::validator(
                dict['x' => $named($name)],
                dict['x' => $rule],
                $trans,
            );
            self::assertSame($passes, $v->passes(), $name.' '.$rule);
        }
        $v = self::validator(
            dict['x' => self::magicFile('jpeg', 'x.jpeg')],
            dict['x' => 'mimes:jpg|extensions:jpg'],
            $trans,
        );
        self::assertFalse($v->passes());
    }

    public function testValidateMimeEnforcesPhpCheck(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['x' => self::magicFile('pdf', 'x.php')],
            dict['x' => 'mimes:pdf'],
            $trans,
        );
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['x' => self::magicFile('php', 'x.php')],
            dict['x' => 'mimes:pdf,php'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    public function testValidateFile(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(dict['x' => '1'], dict['x' => 'file'], $trans);
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => self::file(__FILE__)],
            dict['x' => 'file'],
            $trans,
        );
        self::assertTrue($v->passes());
    }

    // getRules() holds rule checks here, so each is compared by its name
    // and parameters, written as Laravel's rule string.
    public function testMergeRules(): void {
        $v = self::validator(
            dict['x' => 'asl', 'a' => vec[1, 4]],
            dict['x' => vec['alpha', vec['min', 3]], 'a.*' => 'integer'],
            self::getIlluminateArrayTranslator(),
        );
        $v->addRules(dict[
            'x' => vec['required', Rules::fromName('max', vec['10'])],
            'a.1' => 'digits:1',
        ]);
        self::assertEquals(
            dict[
                'x' => vec['alpha', 'min:3', 'required', 'max:10'],
                'a.0' => vec['integer'],
                'a.1' => vec['integer', 'digits:1'],
            ],
            self::ruleStrings($v),
        );
        self::assertTrue($v->passes());
    }

    // getRules() as lowercased rule strings.
    private static function ruleStrings(
        Validator $v,
    ): dict<string, vec<string>> {
        return Dict\map(
            $v->getRules(),
            $checks ==> Vec\map(
                $checks,
                $check ==> Str\lowercase($check->name).
                    (
                        C\is_empty($check->parameters)
                            ? ''
                            : ':'.Str\join($check->parameters, ',')
                    ),
            ),
        );
    }

    private static function passCases(vec<(mixed, string, bool)> $cases): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach ($cases as list($value, $rule, $passes)) {
            $v = self::validator(
                dict['x' => $value],
                dict['x' => $rule],
                $trans,
            );
            self::assertSame(
                $passes,
                $v->passes(),
                ($value is string ? $value : 'value').' '.$rule,
            );
        }
    }

    public function testValidateDateAndFormat(): void {
        self::passCases(vec[
            tuple('2000-01-01', 'date', true),
            tuple('01/01/2000', 'date', true),
            tuple('1325376000', 'date', false),
            tuple('Not a date', 'date', false),
            tuple(vec['Not', 'a', 'date'], 'date', false),
            tuple(new \DateTime(), 'date', true),
            tuple(new \DateTimeImmutable(), 'date', true),
            tuple('2000-01-01', 'date_format:Y-m-d', true),
            tuple('01/01/2001', 'date_format:Y-m-d', false),
            tuple('22000-01-01', 'date_format:Y-m-d', false),
            tuple('00-01-01', 'date_format:Y-m-d', false),
            tuple(vec['Not', 'a', 'date'], 'date_format:Y-m-d', false),
            tuple("Contain null bytes \0", 'date_format:Y-m-d', false),
            // Set current machine date to 31/xx/xxxx
            tuple('2013-02', 'date_format:Y-m', true),
            tuple(
                '2000-01-01T00:00:00Atlantic/Azores',
                'date_format:Y-m-d\\TH:i:se',
                true,
            ),
            tuple('2000-01-01T00:00:00Z', 'date_format:Y-m-d\\TH:i:sT', true),
            tuple(
                '2000-01-01T00:00:00+0000',
                'date_format:Y-m-d\\TH:i:sO',
                true,
            ),
            tuple(
                '2000-01-01T00:00:00+00:30',
                'date_format:Y-m-d\\TH:i:sP',
                true,
            ),
            tuple('2000-01-01 17:43:59', 'date_format:Y-m-d H:i:s', true),
            tuple('2000-01-01 17:43:59', 'date_format:H:i:s', false),
            tuple('2000-01-01 17:43:59', 'date_format:Y-m-d H:i:s,H:i:s', true),
            tuple('17:43:59', 'date_format:Y-m-d H:i:s,H:i:s', true),
            tuple('17:43:59', 'date_format:H:i:s', true),
            tuple('17:43:59', 'date_format:H:i', false),
            tuple('17:43', 'date_format:H:i', true),
        ]);
    }

    // Carbon values become DateTime.
    public function testDateEquals(): void {
        $today = \date('Y-m-d');
        $todayDmy = \date('d/m/Y');
        self::passCases(vec[
            tuple('2000-01-01', 'date_equals:2000-01-01', true),
            tuple(new \DateTime('2000-01-01'), 'date_equals:2000-01-01', true),
            tuple(new \DateTime('2000-01-01'), 'date_equals:2001-01-01', false),
            tuple($today, 'date_equals:today', true),
            tuple($today, 'date_equals:yesterday', false),
            tuple($today, 'date_equals:tomorrow', false),
            tuple($todayDmy, 'date_format:d/m/Y|date_equals:today', true),
            tuple($todayDmy, 'date_format:d/m/Y|date_equals:yesterday', false),
            tuple($todayDmy, 'date_format:d/m/Y|date_equals:tomorrow', false),
            tuple(
                '2012-01-01 17:44:00',
                'date_format:Y-m-d H:i:s|date_equals:2012-01-01 17:44:00',
                true,
            ),
            tuple(
                '2012-01-01 17:44:00',
                'date_format:Y-m-d H:i:s|date_equals:2012-01-01 17:43:59',
                false,
            ),
            tuple(
                '2012-01-01 17:44:00',
                'date_format:Y-m-d H:i:s|date_equals:2012-01-01 17:44:01',
                false,
            ),
            tuple('17:44:00', 'date_format:H:i:s|date_equals:17:44:00', true),
            tuple('17:44:00', 'date_format:H:i:s|date_equals:17:43:59', false),
            tuple('17:44:00', 'date_format:H:i:s|date_equals:17:44:01', false),
            tuple('17:44', 'date_format:H:i|date_equals:17:44', true),
            tuple('17:44', 'date_format:H:i|date_equals:17:43', false),
            tuple('17:44', 'date_format:H:i|date_equals:17:45', false),
            tuple('invalid-date', 'date_equals:1970-01-01 00:00:00', false),
            tuple('1970-01-01 00:00:00', 'date_equals:invalid-date', false),
        ]);
        $v = self::validator(
            dict[
                'start' => new \DateTime('2000-01-01'),
                'ends' => new \DateTime('2000-01-01'),
            ],
            dict['ends' => 'date_equals:start'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertTrue($v->passes());
    }

    public function testBeforeAndAfterDoNotThrowOnNonDateValues(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            dict['start' => vec['2000-01-01'], 'ends' => '2013-01-01'],
            dict['start' => 'date', 'ends' => 'date|after:start'],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['start' => vec['2000-01-01'], 'ends' => '2013-01-01'],
            dict[
                'start' => 'date_format:Y-m-d',
                'ends' => 'date_format:Y-m-d|after:start',
            ],
            $trans,
        );
        self::assertTrue($v->fails());
        $v = self::validator(
            dict['x' => new \DateTimeImmutable('2000-01-01')],
            dict['x' => 'date_format:Y-m-d|before:2012-01-01'],
            $trans,
        );
        self::assertTrue($v->fails());
    }

    // The callback reads the input as a dict in place of Laravel's Fluent.
    // Rule names are compared lowercased.
    public function testSometimesAddingRules(): void {
        $v = self::validator(
            dict['x' => 'foo'],
            dict['x' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('x', 'Confirmed', $i ==> ($i['x'] ?? null) === 'foo');
        self::assertEquals(
            dict['x' => vec['required', 'confirmed']],
            self::ruleStrings($v),
        );

        $v = self::validator(
            dict['x' => ''],
            dict['y' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('x', 'Required', $_ ==> true);
        self::assertEquals(
            dict['x' => vec['required'], 'y' => vec['required']],
            Dict\sort_by_key(self::ruleStrings($v)),
        );

        $v = self::validator(
            dict['x' => 'foo'],
            dict['x' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('x', 'Confirmed', $i ==> ($i['x'] ?? null) === 'bar');
        self::assertEquals(dict['x' => vec['required']], self::ruleStrings($v));

        $v = self::validator(
            dict['x' => 'foo'],
            dict['x' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        // sometimes() checks the added rules at once here, so the made-up
        // rules are registered.
        $v->addExtensions(dict[
            'foo' => ($_, $_, $_, $_) ==> true,
            'bar' => ($_, $_, $_, $_) ==> true,
        ]);
        $v->sometimes('x', 'Foo|Bar', $i ==> ($i['x'] ?? null) === 'foo');
        self::assertEquals(
            dict['x' => vec['required', 'foo', 'bar']],
            self::ruleStrings($v),
        );

        $v = self::validator(
            dict['x' => 'foo'],
            dict['x' => 'Required'],
            self::getIlluminateArrayTranslator(),
        );
        // sometimes() checks the added rules at once here, so the made-up
        // rules are registered.
        $v->addExtensions(dict[
            'foo' => ($_, $_, $_, $_) ==> true,
            'bar' => ($_, $_, $_, $_) ==> true,
        ]);
        $v->sometimes(
            'x',
            vec['Foo', 'Bar:Baz'],
            $i ==> ($i['x'] ?? null) === 'foo',
        );
        self::assertEquals(
            dict['x' => vec['required', 'foo', 'bar:Baz']],
            self::ruleStrings($v),
        );

        $v = self::validator(
            dict['foo' => vec[dict['name' => 'first', 'title' => null]]],
            dict[],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes(
            'foo.*.name',
            'Required|String',
            $i ==> Arr::get($i, 'foo.0.title') is null,
        );
        self::assertEquals(
            dict['foo.0.name' => vec['required', 'string']],
            self::ruleStrings($v),
        );
    }

    public function testValidateSometimesImplicitEachWithAsterisksBeforeAndAfter(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        $data = dict[
            'foo' => vec[
                dict['start' => '2016-04-19', 'end' => '2017-04-19'],
            ],
        ];
        foreach (
            vec[
                tuple('foo.*.start', vec['before:foo.*.end'], true),
                tuple('foo.*.start', 'before:foo.*.end', true),
                tuple('foo.*.end', vec['before:foo.*.start'], false),
                tuple('foo.*.end', vec['after:foo.*.start'], true),
                tuple('foo.*.start', vec['after:foo.*.end'], false),
            ] as list($attribute, $rules, $passes)
        ) {
            $v = self::validator($data, dict[], $trans);
            $v->sometimes($attribute, $rules, $_ ==> true);
            self::assertSame($passes, $v->passes());
        }
    }

    public function testCustomValidators(): void {
        $fails = ($_, $_, $_, $_) ==> false;
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.foo' => 'foo!'], 'en');
        $v = self::validator(
            dict['name' => 'taylor'],
            dict['name' => 'foo'],
            $trans,
        );
        $v->addExtension('foo', $fails);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('foo!', $v->messages()->first('name'));

        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(dict['validation.foo_bar' => 'foo!'], 'en');
        $v = self::validator(
            dict['name' => 'taylor'],
            dict['name' => 'foo_bar'],
            $trans,
        );
        $v->addExtension('FooBar', $fails);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('foo!', $v->messages()->first('name'));

        $v = self::validator(
            dict['name' => 'taylor'],
            dict['name' => 'foo_bar'],
            self::getIlluminateArrayTranslator(),
        );
        $v->addExtension('FooBar', $fails);
        $v->setFallbackMessages(dict['foo_bar' => 'foo!']);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('foo!', $v->messages()->first('name'));

        $v = self::validator(
            dict['name' => 'taylor'],
            dict['name' => 'foo_bar'],
            self::getIlluminateArrayTranslator(),
        );
        $v->addExtensions(dict['FooBar' => $fails]);
        $v->setFallbackMessages(dict['foo_bar' => 'foo!']);
        self::assertFalse($v->passes());
        $v->messages()->setFormat(':message');
        self::assertSame('foo!', $v->messages()->first('name'));
    }

    public function testCustomImplicitValidators(): void {
        $v = self::validator(
            dict[],
            dict['implicit_rule' => 'foo'],
            self::getIlluminateArrayTranslator(),
        );
        $v->addImplicitExtension('implicit_rule', ($_, $_, $_, $_) ==> true);
        self::assertTrue($v->passes());
    }

    public function testCustomDependentValidators(): void {
        $v = self::validator(
            vec[dict['name' => 'Jamie', 'age' => 27]],
            dict['*.name' => 'dependent_rule:*.age'],
            self::getIlluminateArrayTranslator(),
        );
        $v->addDependentExtension(
            'dependent_rule',
            (string $name, $_, $_, Validator $validator) ==>
                Arr::get($validator->getData(), $name) === 'Jamie',
        );
        self::assertTrue($v->passes());
    }

    public function testExceptionThrownOnIncorrectParameterCount(): void {
        $v = self::validator(
            dict[],
            dict['foo' => 'required_if:foo'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $v->passes(),
            'Validation rule required_if requires at least 2 parameters.',
        );
    }

    public function testSometimesOnArraysInImplicitRules(): void {
        $trans = self::getIlluminateArrayTranslator();
        $v = self::validator(
            vec[dict['bar' => 'baz']],
            dict['*.foo' => 'sometimes|required|string'],
            $trans,
        );
        self::assertTrue($v->passes());
        $v = self::validator(
            dict['names' => vec[dict['second' => vec['Taylor']]]],
            dict['names.*.second' => 'sometimes|required|string'],
            $trans,
        );
        self::assertFalse($v->passes());
        self::assertEquals(
            vec['validation.string'],
            $v->errors()->get('names.0.second'),
        );
    }

    public function testValidateImplicitEachWithAsterisksForRequiredNonExistingKey(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple(
                    dict['companies' => vec['spark']],
                    'companies.*.name',
                    'required',
                    false,
                ),
                tuple(
                    dict['names' => vec[dict['second' => 'I have no first']]],
                    'names.*.first',
                    'required',
                    false,
                ),
                tuple(dict[], 'names.*.first', 'required', true),
                tuple(
                    dict['names' => vec[dict['second' => 'I have no first']]],
                    'names.*.first',
                    'required',
                    false,
                ),
                tuple(
                    dict[
                        'people' => vec[
                            dict['cars' => vec[dict['model' => 2005], vec[]]],
                        ],
                    ],
                    'people.*.cars.*.model',
                    'required',
                    false,
                ),
                tuple(
                    dict[
                        'people' => vec[dict[
                            'name' => 'test',
                            'cars' => vec[
                                dict['model' => 2005],
                                dict['name' => 'test2'],
                            ],
                        ]],
                    ],
                    'people.*.cars.*.model',
                    'required',
                    false,
                ),
                tuple(
                    dict[
                        'people' => vec[dict[
                            'phones' => vec['iphone', 'android'],
                            'cars' => vec[
                                dict['model' => 2005],
                                dict['name' => 'test2'],
                            ],
                        ]],
                    ],
                    'people.*.cars.*.model',
                    'required',
                    false,
                ),
                tuple(
                    dict['names' => vec[dict['second' => '2']]],
                    'names.*.first',
                    'sometimes|required',
                    true,
                ),
                tuple(
                    dict[
                        'people' => vec[
                            dict['name' => 'Jon', 'email' => 'a@b.c'],
                            dict['name' => 'Jon'],
                        ],
                    ],
                    'people.*.email',
                    'required',
                    false,
                ),
                tuple(
                    dict[
                        'people' => vec[
                            dict[
                                'name' => 'Jon',
                                'cars' => vec[dict['model' => 2014]],
                            ],
                            dict[
                                'name' => 'Arya',
                                'cars' => vec[dict['name' => 'test']],
                            ],
                        ],
                    ],
                    'people.*.cars.*.model',
                    'required',
                    false,
                ),
            ] as list($data, $attribute, $rule, $passes)
        ) {
            $v = self::validator($data, dict[$attribute => $rule], $trans);
            self::assertSame($passes, $v->passes());
        }
    }

    public function testGetLeadingExplicitAttributePath(): void {
        self::assertNull(
            \Illuminate\Validation\ValidationData::getLeadingExplicitAttributePath(
                '*.email',
            ),
        );
        self::assertSame(
            'foo',
            \Illuminate\Validation\ValidationData::getLeadingExplicitAttributePath(
                'foo.*',
            ),
        );
        self::assertSame(
            'foo.bar',
            \Illuminate\Validation\ValidationData::getLeadingExplicitAttributePath(
                'foo.bar.*.baz',
            ),
        );
        self::assertSame(
            'foo.bar.1',
            \Illuminate\Validation\ValidationData::getLeadingExplicitAttributePath(
                'foo.bar.1',
            ),
        );
    }

    public function testExtractDataFromPath(): void {
        $extract = (?string $path, KeyedContainer<arraykey, mixed> $data) ==>
            \Illuminate\Validation\ValidationData::extractDataFromPath(
                $path,
                $data,
            );
        $data = vec[dict['email' => 'mail'], dict['email' => 'mail2']];
        self::assertEquals(
            dict[0 => dict['email' => 'mail'], 1 => dict['email' => 'mail2']],
            $extract(null, $data),
        );
        $data = dict[
            'cat' => dict['cat1' => vec['name']],
            0 => dict['cat2' => vec['name2']],
        ];
        self::assertEquals(
            dict['cat' => dict['cat1' => vec['name']]],
            $extract('cat.cat1', $data),
        );
        $data = dict[
            'cat' => dict['cat1' => dict['name' => '1', 'price' => 1]],
            0 => dict['cat2' => dict['name' => 2]],
        ];
        self::assertEquals(
            dict['cat' => dict['cat1' => dict['name' => '1']]],
            $extract('cat.cat1.name', $data),
        );
        $data = dict['cat' => dict['name' => '__missing__', 'age' => null]];
        self::assertEquals(
            dict['cat' => dict['name' => '__missing__']],
            $extract('cat.name', $data),
        );
        self::assertEquals(
            dict['cat' => dict['age' => null]],
            $extract('cat.age', $data),
        );
        self::assertEquals(dict[], $extract('cat.absent', $data));
    }

    public function testUsingSettersWithImplicitRules(): void {
        $v = self::validator(
            dict['foo' => vec['a', 'b', 'c']],
            dict['foo.*' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $v->setData(dict['foo' => vec['a', 'b', 'c', 4]]);
        self::assertFalse($v->passes());
        $v = self::validator(
            dict['foo' => vec['a', 'b', 'c']],
            dict['foo.*' => 'string'],
            self::getIlluminateArrayTranslator(),
        );
        $v->setRules(dict['foo.*' => 'integer']);
        self::assertFalse($v->passes());
    }

    // Symfony's File becomes an UploadedFile.
    public function testMultipleFileUploads(): void {
        $v = self::validator(
            dict['file' => vec[self::file(__FILE__), self::file(__FILE__)]],
            dict['file.*' => 'Required|mimes:xls'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertFalse($v->passes());
    }

    public function testFileUploads(): void {
        $v = self::validator(
            dict['file' => self::file(__FILE__)],
            dict['file' => 'Required|mimes:xls'],
            self::getIlluminateArrayTranslator(),
        );
        self::assertFalse($v->passes());
    }

    public function testCustomValidationObjectWithDotKeysIsCorrectlyPassedValue(
    ): void {
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['foo' => dict['foo.bar' => 'baz']],
            dict[
                'foo' => new ValidationValidatorCallbackRule(
                    ($_, $value) ==> $value === dict['foo.bar' => 'baz'],
                    ':attribute must be baz',
                ),
            ],
        );
        self::assertTrue($v->passes());

        // Test failed attributes contains proper entries
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['foo' => dict['foo.bar' => 'baz']],
            dict[
                'foo.foo\\.bar' => new ValidationValidatorCallbackRule(
                    ($_, $_) ==> false,
                    ':attribute must be baz',
                ),
            ],
        );
        self::assertFalse($v->passes());
        self::assertArrayHasKey('foo.foo.bar', $v->failed());
    }

    public function testImplicitCustomValidationObjects(): void {
        $rule = new ValidationValidatorImplicitRule();
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => ''],
            dict['name' => $rule],
        );
        self::assertTrue($v->passes());
        self::assertTrue($rule->called);
    }

    public function testValidateReturnsValidatedData(): void {
        $post = dict[
            'first' => 'john',
            'preferred' => 'john',
            'last' => 'doe',
            'type' => 'admin',
        ];
        $v = self::validator(
            $post,
            dict['first' => 'required', 'preferred' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('type', 'required', $_ ==> false);
        self::assertEquals(
            dict['first' => 'john', 'preferred' => 'john'],
            $v->validate(),
        );
    }

    public function testValidateReturnsValidatedDataNestedRules(): void {
        $post = dict[
            'nested' => dict['foo' => 'bar', 'baz' => ''],
            'array' => vec[1, 2],
        ];
        $v = self::validator(
            $post,
            dict['nested.foo' => 'required', 'array.*' => 'integer'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('type', 'required', $_ ==> false);
        self::assertEquals(
            dict['nested' => dict['foo' => 'bar'], 'array' => vec[1, 2]],
            $v->validate(),
        );
    }

    public function testValidateReturnsValidatedDataNestedChildRules(): void {
        $post = dict[
            'nested' => dict[
                'foo' => 'bar',
                'with' => 'extras',
                'type' => 'admin',
            ],
        ];
        $v = self::validator(
            $post,
            dict['nested.foo' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('nested.type', 'required', $_ ==> false);
        self::assertEquals(
            dict['nested' => dict['foo' => 'bar']],
            $v->validate(),
        );
    }

    public function testValidateReturnsValidatedDataNestedArrayRules(): void {
        $post = dict[
            'nested' => vec[
                dict['bar' => 'baz', 'with' => 'extras', 'type' => 'admin'],
                dict['bar' => 'baz2', 'with' => 'extras', 'type' => 'admin'],
            ],
        ];
        $v = self::validator(
            $post,
            dict['nested.*.bar' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('nested.*.type', 'required', $_ ==> false);
        self::assertEquals(
            dict['nested' => vec[dict['bar' => 'baz'], dict['bar' => 'baz2']]],
            $v->validate(),
        );
    }

    public function testValidateAndValidatedData(): void {
        $post = dict[
            'first' => 'john',
            'preferred' => 'john',
            'last' => 'doe',
            'type' => 'admin',
        ];
        $v = self::validator(
            $post,
            dict['first' => 'required', 'preferred' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->sometimes('type', 'required', $_ ==> false);
        $data = $v->validate();
        $validatedData = $v->validated();
        self::assertEquals(
            dict['first' => 'john', 'preferred' => 'john'],
            $data,
        );
        self::assertEquals($data, $validatedData);
    }

    public function testValidatedNotValidateTwiceData(): void {
        $post = dict[
            'first' => 'john',
            'preferred' => 'john',
            'last' => 'doe',
            'type' => 'admin',
        ];
        $validateCount = new \HH\Lib\Ref(0);
        $v = self::validator(
            $post,
            dict['first' => 'required', 'preferred' => 'required'],
            self::getIlluminateArrayTranslator(),
        );
        $v->after((Validator $_) ==> {
            $validateCount->value++;
        });
        $data = $v->validate();
        $v->validated();
        self::assertEquals(
            dict['first' => 'john', 'preferred' => 'john'],
            $data,
        );
        self::assertSame(1, $validateCount->value);
    }

    // validUuidList, inlined.
    public function testValidateWithValidUuid(): void {
        self::uuidCases(vec[
            tuple('a0a2a2d2-0b87-4a18-83f2-2529882be2de', 'uuid', true),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid', true),
            tuple('00000000-0000-0000-0000-000000000000', 'uuid', true),
            tuple('e60d3f48-95d7-4d8d-aad0-856f29a27da2', 'uuid', true),
            tuple('ff6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid', true),
            tuple('ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 'uuid', true),
            tuple('ff6f8cb0-c57d-31e1-9b21-0800200c9a66', 'uuid', true),
            tuple('ff6f8cb0-c57d-41e1-9b21-0800200c9a66', 'uuid', true),
            tuple('ff6f8cb0-c57d-51e1-9b21-0800200c9a66', 'uuid', true),
            tuple('FF6F8CB0-C57D-11E1-9B21-0800200C9A66', 'uuid', true),
        ]);
    }

    // invalidUuidList, inlined.
    public function testValidateWithInvalidUuid(): void {
        self::uuidCases(vec[
            tuple('not a valid uuid so we can test this', 'uuid', false),
            tuple('zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid', false),
            tuple("145a1e72-d11d-11e8-a8d5-f2801f1b9fd1\n", 'uuid', false),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1 ', 'uuid', false),
            tuple(' 145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid', false),
            tuple('145a1e72-d11d-11e8-a8d5-f2z01f1b9fd1', 'uuid', false),
            tuple('3f6f8cb0-c57d-11e1-9b21-0800200c9a6', 'uuid', false),
            tuple('af6f8cb-c57d-11e1-9b21-0800200c9a66', 'uuid', false),
            tuple('af6f8cb0c57d11e19b210800200c9a66', 'uuid', false),
            tuple('ff6f8cb0-c57da-51e1-9b21-0800200c9a66', 'uuid', false),
        ]);
    }

    // uuidVersionList, inlined.
    public function testValidateWithUuidWithVersionConstraint(): void {
        self::uuidCases(vec[
            tuple('00000000-0000-0000-0000-000000000000', 'uuid', true),
            tuple('00000000-0000-0000-0000-000000000000', 'uuid:0', true),
            tuple('00000000-0000-0000-0000-000000000000', 'uuid:1', false),
            tuple('00000000-0000-0000-0000-000000000000', 'uuid:42', false),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid', true),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid:1', true),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid:4', false),
            tuple('145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 'uuid:42', false),
            tuple('ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 'uuid', true),
            tuple('ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 'uuid:1', false),
            tuple('ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 'uuid:2', true),
            tuple('ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 'uuid:42', false),
            tuple('76a4ba72-cc4e-3e1d-b52d-856382f408c3', 'uuid', true),
            tuple('76a4ba72-cc4e-3e1d-b52d-856382f408c3', 'uuid:1', false),
            tuple('76a4ba72-cc4e-3e1d-b52d-856382f408c3', 'uuid:3', true),
            tuple('76a4ba72-cc4e-3e1d-b52d-856382f408c3', 'uuid:42', false),
            tuple('a0a2a2d2-0b87-4a18-83f2-2529882be2de', 'uuid', true),
            tuple('a0a2a2d2-0b87-4a18-83f2-2529882be2de', 'uuid:1', false),
            tuple('a0a2a2d2-0b87-4a18-83f2-2529882be2de', 'uuid:4', true),
            tuple('a0a2a2d2-0b87-4a18-83f2-2529882be2de', 'uuid:42', false),
            tuple('d3b2b5a9-d433-5c58-b038-4fa13696e357', 'uuid', true),
            tuple('d3b2b5a9-d433-5c58-b038-4fa13696e357', 'uuid:1', false),
            tuple('d3b2b5a9-d433-5c58-b038-4fa13696e357', 'uuid:5', true),
            tuple('d3b2b5a9-d433-5c58-b038-4fa13696e357', 'uuid:42', false),
            tuple('1ef97d97-b5ab-67d8-9f12-5600051f1387', 'uuid', true),
            tuple('1ef97d97-b5ab-67d8-9f12-5600051f1387', 'uuid:1', false),
            tuple('1ef97d97-b5ab-67d8-9f12-5600051f1387', 'uuid:6', true),
            tuple('1ef97d97-b5ab-67d8-9f12-5600051f1387', 'uuid:42', false),
            tuple('0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 'uuid', true),
            tuple('0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 'uuid:1', false),
            tuple('0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 'uuid:7', true),
            tuple('0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 'uuid:42', false),
            tuple('07e80a1f-1629-831f-811f-c595103c91b5', 'uuid', true),
            tuple('07e80a1f-1629-831f-811f-c595103c91b5', 'uuid:1', false),
            tuple('07e80a1f-1629-831f-811f-c595103c91b5', 'uuid:8', true),
            tuple('07e80a1f-1629-831f-811f-c595103c91b5', 'uuid:42', false),
            tuple('FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 'uuid', true),
            tuple('FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 'uuid:1', false),
            tuple('FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 'uuid:42', false),
            tuple('FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 'uuid:max', true),
            tuple('zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid', false),
            tuple('zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid:1', false),
            tuple('zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid:4', false),
            tuple('zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 'uuid:42', false),
        ]);
    }

    private static function uuidCases(
        vec<(string, string, bool)> $cases,
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach ($cases as list($uuid, $rule, $passes)) {
            $v = self::validator(
                dict['foo' => $uuid],
                dict['foo' => $rule],
                $trans,
            );
            self::assertSame($passes, $v->passes(), $uuid.' '.$rule);
        }
    }

    public function testCustomValidationObject(): void {
        $isTaylor = ($_, $value) ==> $value === 'taylor';
        // Test passing case...
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'taylor'],
            dict[
                'name' => new ValidationValidatorCallbackRule(
                    $isTaylor,
                    ':attribute must be taylor',
                ),
            ],
        );
        self::assertTrue($v->passes());

        // Test failing case...
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'adam'],
            dict[
                'name' => vec[new ValidationValidatorCallbackRule(
                    $isTaylor,
                    ':attribute must be taylor',
                )],
            ],
        );
        self::assertTrue($v->fails());
        self::assertSame('name must be taylor', $v->errors()->all()[0]);

        // Test passing case with Closure...
        $closure = new \Illuminate\Validation\ClosureValidationRule(
            ($_, $value, $fail) ==> {
                if ($value !== 'taylor')
                    $fail(
                        ':attribute was '.
                        ($value as string).
                        ' instead of taylor',
                    );
            },
        );
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'taylor'],
            dict['name.*' => $closure],
        );
        self::assertTrue($v->passes());

        // Test failing case with Closure...
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 'adam'],
            dict['name' => $closure],
        );
        self::assertTrue($v->fails());
        self::assertSame('name was adam instead of taylor', $v->errors()
            ->all()[0]);

        // Test complex failing case...
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict[
                'name' => 'taylor',
                'states' => vec['AR', 'TX'],
                'number' => 9,
            ],
            dict[
                'states.*' => new ValidationValidatorCallbackRule(
                    ($_, $value) ==> $value === 'AK' || $value === 'HI',
                    ':attribute must be AR or TX',
                ),
                'name' => new \Illuminate\Validation\ClosureValidationRule(
                    ($_, $value, $fail) ==> {
                        if ($value !== 'taylor')
                            $fail(':attribute must be taylor');
                    },
                ),
                'number' => vec[
                    'required',
                    'integer',
                    new \Illuminate\Validation\ClosureValidationRule(
                        ($_, $value, $fail) ==> {
                            if (($value as int) % 4 !== 0)
                                $fail(':attribute must be divisible by 4');
                        },
                    ),
                ],
            ],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'states.0 must be AR or TX',
            self::errorAt($v, 'states.0', 0),
        );
        self::assertSame(
            'states.1 must be AR or TX',
            self::errorAt($v, 'states.1', 0),
        );
        self::assertSame(
            'number must be divisible by 4',
            self::errorAt($v, 'number', 0),
        );

        // Test array of messages with failing case...
        $twoMessages =
            vec[':attribute must be taylor', ':attribute must be a first name'];
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 42],
            dict[
                'name' => new ValidationValidatorCallbackRule(
                    $isTaylor,
                    $twoMessages,
                ),
            ],
        );
        self::assertTrue($v->fails());
        self::assertSame('name must be taylor', self::errorAt($v, 'name', 0));
        self::assertSame(
            'name must be a first name',
            self::errorAt($v, 'name', 1),
        );

        // Test array of messages with multiple rules for one attribute case...
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['name' => 42],
            dict[
                'name' => vec[
                    new ValidationValidatorCallbackRule(
                        $isTaylor,
                        $twoMessages,
                    ),
                    'string',
                ],
            ],
        );
        self::assertTrue($v->fails());
        self::assertSame('name must be taylor', self::errorAt($v, 'name', 0));
        self::assertSame(
            'name must be a first name',
            self::errorAt($v, 'name', 1),
        );
        self::assertSame('validation.string', self::errorAt($v, 'name', 2));

        // Test access to the validator data
        foreach (
            vec[tuple('foo', true), tuple('bar', false)] as
                list($confirmation, $passes)
        ) {
            $v = new Validator(
                self::getIlluminateArrayTranslator(),
                dict[
                    'password' => 'foo',
                    'password_confirmation' => $confirmation,
                ],
                dict[
                    'password' => vec[
                        new ValidationValidatorConfirmationRule(),
                        'string',
                    ],
                ],
            );
            self::assertSame($passes, $v->passes());
        }
        self::assertSame(
            'The password confirmation does not match.',
            self::errorAt($v, 'password', 0),
        );

        // Test access to the validator
        $rules = dict[
            'base' => vec['integer'],
            'double' => vec['integer', new ValidationValidatorDoubleRule()],
        ];
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['base' => 21, 'double' => 42],
            $rules,
        );
        self::assertTrue($v->passes());
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['base' => 21, 'double' => 10],
            $rules,
        );
        self::assertTrue($v->fails());
        self::assertSame(
            'The double must be the double of base.',
            self::errorAt($v, 'double', 0),
        );
        $v = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['base' => 21, 'double' => 'foo'],
            $rules,
        );
        self::assertTrue($v->fails());
        self::assertCount(1, $v->errors()->get('double'));
        self::assertSame('validation.integer', self::errorAt($v, 'double', 0));
    }

    private static function errorAt(
        Validator $v,
        string $key,
        int $index,
    ): mixed {
        $messages = $v->errors()->get($key);
        return $messages is vec<_> ? $messages[$index] ?? null : null;
    }

    // providesPassingExcludeIfData, inlined.
    public function testExcludeIf(): void {
        foreach (
            vec[
                vec[dict['has_appointment' => vec['required', 'bool'], 'appointment_date' => vec['exclude_if:has_appointment,false', 'required', 'date']], dict['has_appointment' => false, 'appointment_date' => 'should be excluded'], dict['has_appointment' => false]],
                vec[dict['cat' => vec['required', 'string'], 'mouse' => vec['exclude_if:cat,Tom', 'required', 'file']], dict['cat' => 'Tom', 'mouse' => 'should be excluded'], dict['cat' => 'Tom']],
                vec[dict['has_appointment' => vec['required', 'bool'], 'appointment_date' => vec['exclude_if:has_appointment,false', 'required', 'date']], dict['has_appointment' => false], dict['has_appointment' => false]],
                vec[dict['has_appointment' => vec['nullable', 'bool'], 'appointment_date' => vec['exclude_if:has_appointment,null', 'required', 'date']], dict['has_appointment' => true, 'appointment_date' => '2021-03-08'], dict['has_appointment' => true, 'appointment_date' => '2021-03-08']],
                vec[dict['has_appointment' => vec['required', 'bool'], 'appointment_date' => vec['exclude_if:has_appointment,false', 'required', 'date']], dict['has_appointment' => true, 'appointment_date' => '2019-12-13'], dict['has_appointment' => true, 'appointment_date' => '2019-12-13']],
                vec[dict['has_no_appointments' => vec['required', 'bool'], 'has_doctor_appointment' => vec['exclude_if:has_no_appointments,true', 'required', 'bool'], 'doctor_appointment_date' => vec['exclude_if:has_no_appointments,true', 'exclude_if:has_doctor_appointment,false', 'required', 'date']], dict['has_no_appointments' => true, 'has_doctor_appointment' => true, 'doctor_appointment_date' => '2019-12-13'], dict['has_no_appointments' => true]],
                vec[dict['has_no_appointments' => vec['required', 'bool'], 'has_doctor_appointment' => vec['exclude_if:has_no_appointments,true', 'required', 'bool'], 'doctor_appointment_date' => vec['exclude_if:has_no_appointments,true', 'exclude_if:has_doctor_appointment,false', 'required', 'date']], dict['has_no_appointments' => false, 'has_doctor_appointment' => false, 'doctor_appointment_date' => 'should be excluded'], dict['has_no_appointments' => false, 'has_doctor_appointment' => false]],
                vec[dict['has_appointments' => vec['required', 'bool'], 'appointments.*' => vec['exclude_if:has_appointments,false', 'required', 'date']], dict['has_appointments' => false, 'appointments' => vec['2019-05-15', '2020-05-15']], dict['has_appointments' => false]],
                vec[dict['has_appointments' => vec['required', 'bool'], 'appointments.*.date' => vec['exclude_if:has_appointments,false', 'required', 'date'], 'appointments.*.name' => vec['exclude_if:has_appointments,false', 'required', 'string']], dict['has_appointments' => false, 'appointments' => vec[dict['date' => 'should be excluded', 'name' => 'should be excluded']]], dict['has_appointments' => false]],
                vec[dict['has_appointments' => vec['required', 'bool'], 'appointments' => vec['exclude_if:has_appointments,false', 'required', 'array'], 'appointments.*.date' => vec['required', 'date'], 'appointments.*.name' => vec['required', 'string']], dict['has_appointments' => false, 'appointments' => vec[dict['date' => 'should be excluded', 'name' => 'should be excluded']]], dict['has_appointments' => false]],
                vec[dict['has_appointments' => vec['required', 'bool'], 'appointments.*.date' => vec['required', 'date'], 'appointments' => vec['exclude_if:has_appointments,false', 'required', 'array']], dict['has_appointments' => false, 'appointments' => vec[dict['date' => 'should be excluded', 'name' => 'should be excluded']]], dict['has_appointments' => false]],
                vec[dict['vehicles.*.type' => 'required|in:car,boat', 'vehicles.*.wheels' => 'exclude_if:vehicles.*.type,boat|required|numeric'], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => 4], dict['type' => 'boat', 'wheels' => 'should be excluded']]], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => 4], dict['type' => 'boat']]]],
                vec[dict['vehicles.*.type' => 'required|in:car,boat', 'vehicles.*.wheels' => 'exclude_if:vehicles.*.type,boat|required|numeric'], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => 4], dict['type' => 'boat']]], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => 4], dict['type' => 'boat']]]],
                vec[dict['vehicles.*.type' => 'required|in:car,boat', 'vehicles.*.wheels' => 'exclude_if:vehicles.*.type,boat|required|array', 'vehicles.*.wheels.*.color' => 'required|in:red,blue', 'vehicles.*.wheels.*.shape' => 'exclude_unless:vehicles.*.wheels.*.color,red|required|in:square,round'], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => vec[dict['color' => 'red', 'shape' => 'square'], dict['color' => 'blue', 'shape' => 'hexagon'], dict['color' => 'red', 'shape' => 'round', 'junk' => 'no rule, still present'], dict['color' => 'blue', 'shape' => 'triangle']]], dict['type' => 'boat']]], dict['vehicles' => vec[dict['type' => 'car', 'wheels' => vec[dict['color' => 'red', 'shape' => 'square'], dict['color' => 'blue'], dict['color' => 'red', 'shape' => 'round', 'junk' => 'no rule, still present'], dict['color' => 'blue']]], dict['type' => 'boat']]]],
            ] as $case
        ) {
            list($rules, $data, $expected) = self::excludeCase($case);
            $validator = self::validator(
                $data,
                $rules,
                self::getIlluminateArrayTranslator(),
            );
            self::assertTrue(
                $validator->passes(),
                (string)\json_encode($rules),
            );
            self::assertEquals($expected, $validator->validated());
        }
    }

    // providesFailingExcludeIfData, inlined.
    public function testExcludeIfWhenValidationFails(): void {
        foreach (
            vec[
                vec[
                    dict[
                        'has_appointment' => vec['required', 'bool'],
                        'appointment_date' => vec[
                            'exclude_if:has_appointment,false',
                            'required',
                            'date',
                        ],
                    ],
                    dict['has_appointment' => true],
                    dict['appointment_date' => vec['validation.required']],
                ],
                vec[
                    dict[
                        'cat' => vec['required', 'string'],
                        'mouse' =>
                            vec['exclude_if:cat,Tom', 'required', 'file'],
                    ],
                    dict['cat' => 'Bob', 'mouse' => 'not a file'],
                    dict['mouse' => vec['validation.file']],
                ],
                vec[
                    dict[
                        'has_appointments' => vec['required', 'bool'],
                        'appointments' => vec[
                            'exclude_if:has_appointments,false',
                            'required',
                            'array',
                        ],
                        'appointments.*.date' => vec['required', 'date'],
                        'appointments.*.name' => vec['required', 'string'],
                    ],
                    dict[
                        'has_appointments' => true,
                        'appointments' => vec[
                            dict['date' => 'invalid', 'name' => 'Bob'],
                            dict['date' => '2019-05-15'],
                        ],
                    ],
                    dict[
                        'appointments.0.date' => vec['validation.date'],
                        'appointments.1.name' => vec['validation.required'],
                    ],
                ],
                vec[
                    dict[
                        'vehicles.*.price' => 'required|numeric',
                        'vehicles.*.type' => 'required|in:car,boat',
                        'vehicles.*.wheels' =>
                            'exclude_if:vehicles.*.type,boat|required|numeric',
                    ],
                    dict[
                        'vehicles' => vec[
                            dict['price' => 100, 'type' => 'car'],
                            dict['price' => 500, 'type' => 'boat'],
                        ],
                    ],
                    dict['vehicles.0.wheels' => vec['validation.required']],
                ],
                vec[
                    dict[
                        'vehicles.*.type' => 'required|in:car,boat',
                        'vehicles.*.wheels' =>
                            'exclude_if:vehicles.*.type,boat|required|array',
                        'vehicles.*.wheels.*.color' => 'required|in:red,blue',
                        'vehicles.*.wheels.*.shape' =>
                            'exclude_unless:vehicles.*.wheels.*.color,red|required|in:square,round',
                    ],
                    dict[
                        'vehicles' => vec[
                            dict[
                                'type' => 'car',
                                'wheels' => vec[
                                    dict['color' => 'red', 'shape' => 'square'],
                                    dict[
                                        'color' => 'blue',
                                        'shape' => 'hexagon',
                                    ],
                                    dict[
                                        'color' => 'red',
                                        'shape' => 'hexagon',
                                    ],
                                    dict[
                                        'color' => 'blue',
                                        'shape' => 'triangle',
                                    ],
                                ],
                            ],
                            dict[
                                'type' => 'boat',
                                'wheels' => 'should be excluded',
                            ],
                        ],
                    ],
                    dict['vehicles.0.wheels.2.shape' => vec['validation.in']],
                ],
            ] as $case
        ) {
            list($rules, $data, $expected) = self::excludeCase($case);
            $validator = self::validator(
                $data,
                $rules,
                self::getIlluminateArrayTranslator(),
            );
            self::assertTrue($validator->fails(), (string)\json_encode($rules));
            self::assertEquals($expected, $validator->messages()->toArray());
        }
    }

    private static function excludeCase(
        vec<KeyedContainer<arraykey, mixed>> $case,
    ): (
        KeyedContainer<arraykey, mixed>,
        KeyedContainer<arraykey, mixed>,
        KeyedContainer<arraykey, mixed>,
    ) {
        return tuple($case[0], $case[1], $case[2]);
    }

    public function testItCanTranslateMessagesForClosureBasedRules(): void {
        $trans = self::getIlluminateArrayTranslator();
        $trans->addLines(
            dict['validation.translated-error' => 'Translated error message.'],
            'en',
        );
        $rule = new \Illuminate\Validation\ClosureValidationRule(
            ($_, $_, $fail) ==> {
                $fail('validation.translated-error')->translate();
                $fail('validation.not-translated-message')->translate();
            },
        );
        $validator =
            new Validator($trans, dict['foo' => 'bar'], dict['foo' => $rule]);
        self::assertTrue($validator->fails());
        self::assertEquals(
            dict[
                'foo' => vec[
                    'Translated error message.',
                    'validation.not-translated-message',
                ],
            ],
            $validator->messages()->messages(),
        );
    }

    public function testItCanSpecifyTheValidationErrorKeyForTheErrorMessageForClosureBasedRules(
    ): void {
        $rule = new \Illuminate\Validation\ClosureValidationRule(
            ($_, $_, $fail) ==> {
                $fail('bar.baz', 'Another attribute error.');
                $fail('This attribute error.');
            },
        );
        $validator = new Validator(
            self::getIlluminateArrayTranslator(),
            dict['foo' => 'xxxx'],
            dict['foo' => $rule],
        );
        self::assertFalse($validator->passes());
        self::assertEquals(
            dict[
                'bar.baz' => vec['Another attribute error.'],
                'foo' => vec['This attribute error.'],
            ],
            $validator->messages()->messages(),
        );
    }

    // untrimmableWhitespaceLiteralParameterRules, inlined.
    public function testItFailsSizeRulesForNumericStringsWithUntrimmableWhitespaceWithoutThrowing(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (vec["\x0C5", "5\x0C"] as $value) {
            foreach (
                vec[
                    'min:3',
                    'max:3',
                    'size:3',
                    'between:1,5',
                    'gt:0',
                    'lt:10',
                    'gte:0',
                    'lte:10',
                ] as $rule
            ) {
                $validator = self::validator(
                    dict['foo' => $value],
                    dict['foo' => vec['numeric', $rule]],
                    $trans,
                );
                self::assertFalse($validator->passes(), $rule);
            }
        }
    }

    // untrimmableWhitespaceFieldComparisonRules, inlined.
    public function testItFailsFieldComparisonRulesForUntrimmableWhitespaceWithoutThrowing(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (vec['gt:bar', 'lt:bar', 'gte:bar', 'lte:bar'] as $rule) {
            foreach (vec["\x0C5", "5\x0C"] as $value) {
                foreach (
                    vec[
                        dict['foo' => $value, 'bar' => 5],
                        dict['foo' => 5, 'bar' => $value],
                    ] as $data
                ) {
                    $validator = self::validator(
                        $data,
                        dict['foo' => vec['numeric', $rule]],
                        $trans,
                    );
                    self::assertFalse($validator->passes(), $rule);
                }
            }
        }
    }

    // outsideRangeExponents, inlined.
    public function testItLimitsLengthOfScientificNotationExponent(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                '1.0e+1001',
                '1.0E+1001',
                '1.0e1001',
                '1.0E1001',
                '1.0e-1001',
                '1.0E-1001',
            ] as $value
        ) {
            $validator = self::validator(
                dict['foo' => $value],
                dict['foo' => 'numeric|min:3'],
                $trans,
            );
            self::assertFalse($validator->passes(), $value);
        }
    }

    // outsideRangeExponentRules, inlined.
    public function testItLimitsScientificNotationExponentForMultipleOfAndFieldComparisons(
    ): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple(dict['foo' => '1e-100000000'], 'multiple_of:2'),
                tuple(dict['foo' => '1e-100000000', 'bar' => 2], 'gt:bar'),
                tuple(dict['foo' => '1e-100000000', 'bar' => 2], 'gte:bar'),
                tuple(dict['foo' => '1e-100000000', 'bar' => 2], 'lt:bar'),
                tuple(dict['foo' => '1e-100000000', 'bar' => 2], 'lte:bar'),
            ] as list($data, $rule)
        ) {
            $validator = self::validator(
                $data,
                dict['foo' => vec['numeric', $rule]],
                $trans,
            );
            self::assertFalse($validator->passes(), $rule);
        }
    }

    // withinRangeExponents, inlined.
    public function testItAllowsScientificNotationWithinRange(): void {
        $trans = self::getIlluminateArrayTranslator();
        foreach (
            vec[
                tuple('1.0e+1000', 'min:3'),
                tuple('1.0E+1000', 'min:3'),
                tuple('1.0e1000', 'min:3'),
                tuple('1.0E1000', 'min:3'),
                tuple('1.0e-1000', 'max:3'),
                tuple('1.0E-1000', 'max:3'),
            ] as list($value, $rule)
        ) {
            $validator = self::validator(
                dict['foo' => $value],
                dict['foo' => vec['numeric', $rule]],
                $trans,
            );
            self::assertTrue($validator->passes(), $value);
        }
    }

    public function testItCanConfigureAllowedExponentRange(): void {
        $validator = self::validator(
            dict['foo' => '1.0e-1000'],
            dict['foo' => vec['numeric', 'max:3']],
            self::getIlluminateArrayTranslator(),
        );
        $seen = new \HH\Lib\Ref(null);
        $withinRange = new \HH\Lib\Ref(true);
        $validator->ensureExponentWithinAllowedRangeUsing(
            (int $scale, string $attribute, string $value) ==> {
                $seen->value = tuple($scale, $attribute, $value);
                return $withinRange->value;
            },
        );
        self::assertTrue($validator->passes());
        self::assertEquals(tuple(-1000, 'foo', '1.0e-1000'), $seen->value);
        $withinRange->value = false;
        self::assertFalse($validator->passes());
    }

    // whenFails() returns the validator here, as Hack callbacks return
    // void, so the test checks which callback ran.
    public function testWhenFails(): void {
        $trans = self::getIlluminateArrayTranslator();
        $ran = new \HH\Lib\Ref('');
        $v = self::validator(
            dict['text' => 'abcdef'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $v->whenFails($_ ==> {
            $ran->value = 'whenFails';
        });
        self::assertSame('whenFails', $ran->value);

        $ran->value = '';
        $v = self::validator(
            dict['text' => 'abc'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $result = $v->whenFails($_ ==> {
            $ran->value = 'whenFails';
        });
        self::assertSame($v, $result);
        self::assertSame('', $ran->value);

        $v = self::validator(
            dict['text' => 'abc'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $v->whenFails(
            $_ ==> {
                $ran->value = 'whenFails';
            },
            $_ ==> {
                $ran->value = 'whenNotFails';
            },
        );
        self::assertSame('whenNotFails', $ran->value);
    }

    public function testWhenPasses(): void {
        $trans = self::getIlluminateArrayTranslator();
        $ran = new \HH\Lib\Ref('');
        $v = self::validator(
            dict['text' => 'abc'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $v->whenPasses($_ ==> {
            $ran->value = 'whenPasses';
        });
        self::assertSame('whenPasses', $ran->value);

        $ran->value = '';
        $v = self::validator(
            dict['text' => 'abcdef'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $result = $v->whenPasses($_ ==> {
            $ran->value = 'whenPasses';
        });
        self::assertSame($v, $result);
        self::assertSame('', $ran->value);

        $v = self::validator(
            dict['text' => 'abcdef'],
            dict['text' => 'string|max:5'],
            $trans,
        );
        $v->whenPasses(
            $_ ==> {
                $ran->value = 'whenPasses';
            },
            $_ ==> {
                $ran->value = 'whenNotPasses';
            },
        );
        self::assertSame('whenNotPasses', $ran->value);
    }

    private static function validator(
        KeyedContainer<arraykey, mixed> $data,
        KeyedContainer<arraykey, mixed> $rules,
        ?Translator $translator = null,
        KeyedContainer<arraykey, mixed> $messages = dict[],
        KeyedContainer<arraykey, mixed> $attributes = dict[],
    ): Validator {
        $parsed = dict[];
        foreach ($rules as $attribute => $spec) {
            if ($spec is string) {
                $parsed[(string)$attribute] = $spec;
                continue;
            }
            invariant($spec is Traversable<_>, 'Rules are a string or list');
            // Laravel skips empty rules and reads ['min', 3] as min:3,
            // through ValidationRuleParser::parse().
            $list = vec[];
            foreach ($spec as $rule) {
                if ($rule === vec[]) continue;
                if ($rule is vec<_>) {
                    list($name, $parameters) = ValidationRuleParser::parse(
                        Vec\map($rule, $part ==> $part as arraykey),
                    );
                    $list[] = Rules::fromName($name, $parameters);
                } else {
                    $list[] = $rule as string;
                }
            }
            $parsed[(string)$attribute] = $list;
        }
        return new Validator(
            $translator,
            dict($data),
            $parsed,
            self::lines($messages),
            self::lines($attributes),
        );
    }

    // Laravel's custom message and attribute arrays, which are flat here:
    // nested lines such as ['max' => ['string' => ...]] become "max.string".
    private static function lines(
        KeyedContainer<arraykey, mixed> $lines,
    ): dict<string, string> {
        $flat = dict[];
        foreach (Arr::dot($lines) as $key => $line) {
            $flat[(string)$key] = $line as string;
        }
        return $flat;
    }

    public function testParsingTablesFromModels(): void {
        $v =
            new Validator(self::getIlluminateArrayTranslator(), dict[], dict[]);

        $explicit_table_with_connection_prefix =
            $v->parseTable('connection.table');
        self::assertSame(
            'connection',
            $explicit_table_with_connection_prefix[0],
        );
        self::assertSame('table', $explicit_table_with_connection_prefix[1]);

        $raw_no_connection = $v->parseTable('table');
        self::assertNull($raw_no_connection[0]);
        self::assertSame('table', $raw_no_connection[1]);
    }

    public function testGuessingQueryColumns(): void {
        $v = self::validator(
            dict['users' => vec[dict['email' => 'a@b.c']]],
            dict['users.*.email' => 'required'],
        );
        self::assertTrue($v->passes());
        self::assertSame(
            'email',
            $v->getQueryColumn(vec['users'], 'users.0.email'),
        );
        self::assertSame(
            'mail',
            $v->getQueryColumn(vec['users', 'mail'], 'users.0.email'),
        );
        self::assertSame(
            'email',
            $v->getQueryColumn(vec['users', 'NULL'], 'users.0.email'),
        );
        self::assertSame('other.email', $v->guessColumnForQuery('other.email'));
    }

    private static function getIlluminateArrayTranslator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

// The anonymous __toString classes, named, as Hack has no anonymous
// classes.
final class ValidationValidatorStringable {
    public function __construct(private string $value) {}

    public function __toString(): string {
        return $this->value;
    }
}

<<__EntryPoint>>
async function laravel_validation_validator_test(): Awaitable<void> {
    await (new ValidationValidatorTest())->run();
}

// The anonymous Rule class of testInlineValidationMessagesForRuleObjectsAreRespected.
final class ValidationValidatorFailingRule
    implements \Illuminate\Contracts\Validation\Rule {
    public function passes(string $_attribute, mixed $_value): bool {
        return false;
    }

    public function message(): \Illuminate\Contracts\Validation\RuleMessage {
        return 'this is my message';
    }
}

// The anonymous empty Countable of prohibitedRulesData.
final class ValidationValidatorEmptyCountable implements \Countable {
    public function count(): int {
        return 0;
    }
}

// Upstream's anonymous Rule classes that pass by a check and fail with a
// message.
final class ValidationValidatorCallbackRule
    implements \Illuminate\Contracts\Validation\Rule {
    public function __construct(
        private (function(string, mixed): bool) $check,
        private \Illuminate\Contracts\Validation\RuleMessage $message,
    ) {}

    public function passes(string $attribute, mixed $value): bool {
        return ($this->check)($attribute, $value);
    }

    public function message(): \Illuminate\Contracts\Validation\RuleMessage {
        return $this->message;
    }
}

// The anonymous ImplicitRule of testImplicitCustomValidationObjects.
final class ValidationValidatorImplicitRule
    implements \Illuminate\Contracts\Validation\ImplicitRule {
    public bool $called = false;

    public function passes(string $_attribute, mixed $_value): bool {
        $this->called = true;
        return true;
    }

    public function message(): \Illuminate\Contracts\Validation\RuleMessage {
        return 'message';
    }
}

// The anonymous DataAwareRule of testCustomValidationObject.
final class ValidationValidatorConfirmationRule
    implements
        \Illuminate\Contracts\Validation\Rule,
        \Illuminate\Contracts\Validation\DataAwareRule {
    private dict<arraykey, mixed> $data = dict[];

    /* HAKANA_IGNORE[UnusedReturnValue] Implements DataAwareRule. */
    public function setData(dict<arraykey, mixed> $data): this {
        $this->data = $data;
        return $this;
    }

    public function passes(string $_attribute, mixed $value): bool {
        return $value === ($this->data['password_confirmation'] ?? null);
    }

    public function message(): \Illuminate\Contracts\Validation\RuleMessage {
        return vec['The :attribute confirmation does not match.'];
    }
}

// The anonymous ValidatorAwareRule of testCustomValidationObject.
final class ValidationValidatorDoubleRule
    implements
        \Illuminate\Contracts\Validation\Rule,
        \Illuminate\Contracts\Validation\ValidatorAwareRule {
    private ?Validator $validator = null;

    /* HAKANA_IGNORE[UnusedReturnValue] Implements ValidatorAwareRule. */
    public function setValidator(Validator $validator): this {
        $this->validator = $validator;
        return $this;
    }

    public function passes(string $attribute, mixed $value): bool {
        $validator = $this->validator as nonnull;
        if ($validator->errors()->hasAny(vec['base', $attribute])) return true;
        return $value === 2 * (($validator->getData()['base'] ?? 0) as int);
    }

    public function message(): \Illuminate\Contracts\Validation\RuleMessage {
        return vec['The :attribute must be the double of base.'];
    }
}
