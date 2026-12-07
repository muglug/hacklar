namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Support\ValidatedInput;

/**
 * Port of laravel/framework tests/Support/ValidatedInputTest.php; the
 * shared assertions, and what they leave out, are in
 * Concerns\TestsInteractsWithDataContract.
 *
 * Left out: $input->name in test_can_access_input and
 * test_can_merge_items — Hack has no magic property access.
 * $input['name'] is written $input->offsetGet('name'), as Hack allows
 * index syntax only on Hack arrays and ValidatedInput is a class.
 * Left out: the UploadedFile assertions of test_file_method — the
 * project has no UploadedFile::fake(), and an UploadedFile can only be
 * built from a real HHVM upload (is_uploaded_file); the null and default
 * results for a non-file and a missing key are kept.
 */
final class ValidatedInputTest extends TestCase {
    use Concerns\TestsInteractsWithDataContract;

    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'test_can_access_input',
                async () ==> $this->test_can_access_input(),
            ),
            tuple(
                'test_can_merge_items',
                async () ==> $this->test_can_merge_items(),
            ),
            tuple(
                'test_exists_method',
                async () ==> $this->test_exists_method(),
            ),
            tuple('test_has_method', async () ==> $this->test_has_method()),
            tuple(
                'test_has_any_method',
                async () ==> $this->test_has_any_method(),
            ),
            tuple(
                'test_when_has_method',
                async () ==> $this->test_when_has_method(),
            ),
            tuple(
                'test_filled_method',
                async () ==> $this->test_filled_method(),
            ),
            tuple(
                'test_is_not_filled_method',
                async () ==> $this->test_is_not_filled_method(),
            ),
            tuple(
                'test_any_filled_method',
                async () ==> $this->test_any_filled_method(),
            ),
            tuple(
                'test_when_filled_method',
                async () ==> $this->test_when_filled_method(),
            ),
            tuple(
                'test_when_enum_method',
                async () ==> $this->test_when_enum_method(),
            ),
            tuple(
                'test_missing_method',
                async () ==> $this->test_missing_method(),
            ),
            tuple(
                'test_when_missing_method',
                async () ==> $this->test_when_missing_method(),
            ),
            tuple('test_keys_method', async () ==> $this->test_keys_method()),
            tuple('test_all_method', async () ==> $this->test_all_method()),
            tuple('test_input_method', async () ==> $this->test_input_method()),
            tuple('test_str_method', async () ==> $this->test_str_method()),
            tuple(
                'test_string_method',
                async () ==> $this->test_string_method(),
            ),
            tuple(
                'test_boolean_method',
                async () ==> $this->test_boolean_method(),
            ),
            tuple(
                'test_integer_method',
                async () ==> $this->test_integer_method(),
            ),
            tuple('test_float_method', async () ==> $this->test_float_method()),
            tuple('test_clamp_method', async () ==> $this->test_clamp_method()),
            tuple('test_date_method', async () ==> $this->test_date_method()),
            tuple(
                'test_interval_method',
                async () ==> $this->test_interval_method(),
            ),
            tuple('test_uuid_method', async () ==> $this->test_uuid_method()),
            tuple('test_ulid_method', async () ==> $this->test_ulid_method()),
            tuple('test_enum_method', async () ==> $this->test_enum_method()),
            tuple('test_enums_method', async () ==> $this->test_enums_method()),
            tuple('test_array_method', async () ==> $this->test_array_method()),
            tuple('test_file_method', async () ==> $this->test_file_method()),
            tuple(
                'test_collect_method',
                async () ==> $this->test_collect_method(),
            ),
            tuple('test_only_method', async () ==> $this->test_only_method()),
            tuple(
                'test_except_method',
                async () ==> $this->test_except_method(),
            ),
            tuple('test_null_values', async () ==> $this->test_null_values()),
        ];
    }

    public function test_can_access_input(): void {
        $input = new ValidatedInput(dict['name' => 'Taylor', 'votes' => 100]);

        self::assertSame('Taylor', $input->offsetGet('name'));
        self::assertEquals(dict['name' => 'Taylor'], $input->all(vec['name']));
        self::assertEquals(dict['name' => 'Taylor'], $input->only(vec['name']));
        self::assertEquals(
            dict['name' => 'Taylor'],
            $input->except(vec['votes']),
        );
        self::assertEquals(
            dict['name' => 'Taylor', 'votes' => 100],
            $input->all(),
        );
    }

    public function test_can_merge_items(): void {
        $input = new ValidatedInput(dict['name' => 'Taylor']);

        $input = $input->merge(dict['votes' => 100]);

        self::assertSame('Taylor', $input->offsetGet('name'));
        self::assertEquals(dict['name' => 'Taylor'], $input->only(vec['name']));
        self::assertEquals(
            dict['name' => 'Taylor'],
            $input->except(vec['votes']),
        );
        self::assertEquals(
            dict['name' => 'Taylor', 'votes' => 100],
            $input->all(),
        );
    }

    public function test_exists_method(): void {
        $this->assertDataExistsContract();
        $this->assertDataExistsNestedContract();
    }

    public function test_has_method(): void {
        $this->assertDataHasContract();
        $this->assertDataHasNestedContract();
    }

    public function test_has_any_method(): void {
        $this->assertDataHasAnyContract();
        $this->assertDataHasAnyNestedContract();
    }

    public function test_when_has_method(): void {
        $this->assertDataWhenHasContract();
        $this->assertDataWhenHasNestedContract();
    }

    public function test_filled_method(): void {
        $this->assertDataFilledContract();
        $this->assertDataFilledNestedContract();
    }

    public function test_is_not_filled_method(): void {
        $this->assertDataIsNotFilledContract();
        $this->assertDataIsNotFilledNestedContract();
    }

    public function test_any_filled_method(): void {
        $this->assertDataAnyFilledContract();
        $this->assertDataAnyFilledNestedContract();
    }

    public function test_when_filled_method(): void {
        $this->assertDataWhenFilledContract();
        $this->assertDataWhenFilledNestedContract();
    }

    public function test_when_enum_method(): void {
        $this->assertDataWhenEnumContract();
    }

    public function test_missing_method(): void {
        $this->assertDataMissingContract();
        $this->assertDataMissingNestedContract();
    }

    public function test_when_missing_method(): void {
        $this->assertDataWhenMissingContract();
        $this->assertDataWhenMissingNestedContract();
    }

    public function test_keys_method(): void {
        $input = new ValidatedInput(dict[
            'name' => 'Fatih',
            'surname' => 'AYDIN',
            'foo' => dict['bar' => null, 'baz' => ''],
        ]);

        self::assertEquals(vec['name', 'surname', 'foo'], $input->keys());
    }

    public function test_all_method(): void {
        $input = new ValidatedInput(dict[
            'name' => 'Fatih',
            'surname' => 'AYDIN',
            'foo' => dict['bar' => null, 'baz' => ''],
        ]);

        self::assertEquals(
            dict[
                'name' => 'Fatih',
                'surname' => 'AYDIN',
                'foo' => dict['bar' => null, 'baz' => ''],
            ],
            $input->all(),
        );
    }

    public function test_input_method(): void {
        $input = new ValidatedInput(dict[
            'name' => 'Fatih',
            'surname' => 'AYDIN',
            'foo' => dict['bar' => null, 'baz' => ''],
        ]);

        self::assertSame('Fatih', $input->input('name'));
        self::assertNull($input->input('foo.bar'));
        self::assertSame('test', $input->input('foo.bat', 'test'));
    }

    public function test_str_method(): void {
        $this->assertDataStrContract();
    }

    public function test_string_method(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function test_boolean_method(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
        $this->assertDataBooleanStrictNativeValuesContract();
    }

    public function test_integer_method(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function test_float_method(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function test_clamp_method(): void {
        $this->assertDataClampContract();
    }

    public function test_date_method(): void {
        $this->assertDataDateContract();
    }

    public function test_interval_method(): void {
        $this->assertDataIntervalContract();
    }

    public function test_uuid_method(): void {
        $this->assertDataUuidContract();
    }

    public function test_ulid_method(): void {
        $this->assertDataUlidContract();
    }

    public function test_enum_method(): void {
        $this->assertDataEnumContract();
        $this->assertDataEnumNestedContract();
    }

    public function test_enums_method(): void {
        $this->assertDataEnumsContract();
    }

    public function test_array_method(): void {
        $this->assertDataArrayContract();
        $this->assertDataArrayArrayableContract();
    }

    public function test_file_method(): void {
        $input = new ValidatedInput(dict['name' => 'Taylor']);

        self::assertNull($input->file('name'));
        self::assertNull($input->file('missing'));
        self::assertSame('default', $input->file('missing', 'default'));
        self::assertSame('default', $input->file('name', 'default'));
    }

    public function test_collect_method(): void {
        $this->assertDataCollectContract();
        $this->assertDataCollectNestedContract();
    }

    public function test_only_method(): void {
        $this->assertDataOnlyContract();
        $this->assertDataOnlyNestedContract();
    }

    public function test_except_method(): void {
        $this->assertDataExceptContract();
        $this->assertDataExceptNestedContract();
    }

    public function test_null_values(): void {
        $this->assertDataNullValuesContract();
        $this->assertDataNullValuesIgnoreDefaultsContract();
        $this->assertDataNestedNullValuesContract();
    }

    <<__Override>>
    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): ValidatedInput {
        return new ValidatedInput($data);
    }
}

<<__EntryPoint>>
async function laravel_support_validated_input_test(): Awaitable<void> {
    await (new ValidatedInputTest())->run();
}
