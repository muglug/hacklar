namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\Check;
use type Illuminate\Support\Arr;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of the tests in laravel/framework tests/Validation/ValidationValidatorTest.php
 * that build validators from data, rule strings, custom messages and
 * attribute names, and translators, converted mechanically from the
 * upstream file.
 *
 * Rules here are typed Check values, so validator() turns Laravel's rule
 * strings ("required|max:5") into checks that call the matching validateX
 * method by name, as Laravel's ValidationRuleParser and validateAttribute
 * do. Custom messages and attribute names are flat dicts here, so nested
 * arrays such as ['max' => ['string' => ...]] become "max.string" keys.
 * Upstream's translator is an Illuminate\Translation\Translator over an
 * empty ArrayLoader, so a test that passes no translator gets the
 * validator's default English lines instead.
 *
 * Left out: the upstream tests that use files, presence verifiers,
 * closures, custom rule objects or extensions, class-based replacers and
 * validators, sometimes(), Carbon or DateTime values, data providers, or
 * mocks.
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

    private static function validator(
        KeyedContainer<arraykey, mixed> $data,
        KeyedContainer<arraykey, mixed> $rules,
        ?Translator $translator = null,
        KeyedContainer<arraykey, mixed> $messages = dict[],
        KeyedContainer<arraykey, mixed> $attributes = dict[],
    ): Validator {
        $parsed = dict[];
        foreach ($rules as $attribute => $spec) {
            $list = $spec is string ? Str\split($spec, '|') : $spec;
            invariant($list is Traversable<_>, 'Rules are a string or list');
            // Laravel skips empty rules and reads ['min', 3] as min:3.
            $checks = vec[];
            foreach ($list as $rule) {
                if ($rule === '' || $rule === vec[]) continue;
                if ($rule is vec<_>) {
                    $name = $rule[0] as string;
                    $checks[] = self::check(
                        self::studly($name),
                        Vec\map(
                            Vec\drop($rule, 1),
                            $p ==> (string)($p as arraykey),
                        ),
                    );
                } else {
                    $checks[] = self::rule($rule as string);
                }
            }
            $parsed[(string)$attribute] = $checks;
        }
        $validator = new Validator($translator, dict($data));
        $validator->setRules($parsed);
        $validator->setCustomMessages(self::lines($messages));
        $validator->setAttributeNames(self::lines($attributes));
        return $validator;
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

    private static function getIlluminateArrayTranslator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }

    private static ?(Validator, vec<mixed>) $call = null;

    <<__DynamicallyCallable>>
    public static function callTarget(): Validator {
        return (self::$call as nonnull)[0];
    }

    <<__DynamicallyCallable>>
    public static function callArguments(): vec<mixed> {
        return (self::$call as nonnull)[1];
    }

    // Laravel's ValidationRuleParser::parseStringRule: the studly rule
    // name, with regex parameters kept whole and others read as CSV.
    private static function rule(string $spec): Check {
        $parts = Str\split($spec, ':', 2);
        $name = self::studly($parts[0]);
        $parameters = vec[];
        if (C\count($parts) === 2) {
            $parameters = C\contains(
                vec['regex', 'not_regex', 'notregex'],
                Str\lowercase($parts[0]),
            )
                ? vec[$parts[1]]
                : Vec\map(\str_getcsv($parts[1]), $p ==> (string)$p);
        }
        return self::check($name, $parameters);
    }

    private static function studly(string $rule): string {
        $name = Str\join(
            Vec\map(
                Str\split(Str\replace($rule, '-', '_'), '_'),
                $word ==> Str\capitalize($word),
            ),
            '',
        );
        return dict['Int' => 'Integer', 'Bool' => 'Boolean'][$name] ?? $name;
    }

    private static function check(
        string $name,
        vec<string> $parameters,
    ): Check {
        $method = 'validate'.$name;
        return new Check(
            $name,
            $parameters,
            ($validator, $attribute, $value, $parameters) ==> {
                $arity = (new \ReflectionMethod($validator, $method))
                    ->getNumberOfParameters();
                self::$call = tuple(
                    $validator,
                    Vec\take(vec[$attribute, $value, $parameters], $arity),
                );
                // Fetched as dynamic values, which Hack calls by name.
                /* HH_IGNORE[12039] Fetched by name. */
                $target = \HH\dynamic_class_meth(self::class, 'callTarget')();
                /* HH_IGNORE[12039] Fetched by name. */
                /* HAKANA_IGNORE[UnusedAssignmentInClosure] Spread into the dynamic call. */
                $arguments = \HH\dynamic_class_meth(self::class, 'callArguments')();
                /* HH_IGNORE[12038] Laravel calls rules by name. */
                /* HAKANA_IGNORE[MixedAnyMethodCall] Laravel calls rules by name. */
                return $target->$method(...$arguments) === true;
            },
        );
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
