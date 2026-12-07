namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Validation\Check;
use type Illuminate\Validation\Validator;

/**
 * Port of the tests in laravel/framework tests/Validation/ValidationValidatorTest.php
 * that only build validators from data and rule strings and assert
 * passes() or fails(), converted mechanically from the upstream file.
 *
 * Rules here are typed Check values, so validator() turns Laravel's rule
 * strings ("required|max:5") into checks that call the matching validateX
 * method by name, as Laravel's ValidationRuleParser and validateAttribute
 * do. The translator argument is dropped, as these tests read no messages.
 *
 * Left out: the upstream tests that read messages, use translators,
 * files, presence verifiers, custom rules or closures, or other APIs —
 * they need hand porting.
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

    private static function validator(
        KeyedContainer<arraykey, mixed> $data,
        KeyedContainer<arraykey, mixed> $rules,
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
        $validator = new Validator(dict($data));
        $validator->setRules($parsed);
        return $validator;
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
