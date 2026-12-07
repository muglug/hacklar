namespace Hacklar\Test\Laravel\Support;

use type Hacklar\DataPath;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Traits\{DataKeys, InteractsWithData};

/**
 * Port of laravel/framework tests/Support/SupportInteractsWithDataTest.php;
 * the shared assertions, and what they leave out, are in
 * Concerns\TestsInteractsWithDataContract. The anonymous class that uses
 * the trait is the named InteractsWithDataSubject, as Hack has no
 * anonymous classes.
 */
final class SupportInteractsWithDataTest extends TestCase {
    use Concerns\TestsInteractsWithDataContract;

    public function testExistsMethod(): void {
        $this->assertDataExistsContract();
        $this->assertDataExistsNestedContract();
    }

    public function testHasMethod(): void {
        $this->assertDataHasContract();
        $this->assertDataHasNestedContract();
    }

    public function testHasAnyMethod(): void {
        $this->assertDataHasAnyContract();
        $this->assertDataHasAnyNestedContract();
    }

    public function testWhenHasMethod(): void {
        $this->assertDataWhenHasContract();
        $this->assertDataWhenHasNestedContract();
    }

    public function testFilledMethod(): void {
        $this->assertDataFilledContract();
        $this->assertDataFilledNestedContract();
    }

    public function testIsNotFilledMethod(): void {
        $this->assertDataIsNotFilledContract();
        $this->assertDataIsNotFilledNestedContract();
    }

    public function testAnyFilledMethod(): void {
        $this->assertDataAnyFilledContract();
        $this->assertDataAnyFilledNestedContract();
    }

    public function testWhenFilledMethod(): void {
        $this->assertDataWhenFilledContract();
        $this->assertDataWhenFilledNestedContract();
    }

    public function testWhenEnumMethod(): void {
        $this->assertDataWhenEnumContract();
    }

    public function testMissingMethod(): void {
        $this->assertDataMissingContract();
        $this->assertDataMissingNestedContract();
    }

    public function testWhenMissingMethod(): void {
        $this->assertDataWhenMissingContract();
        $this->assertDataWhenMissingNestedContract();
    }

    public function testStrMethod(): void {
        $this->assertDataStrContract();
    }

    public function testStringMethod(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function testBooleanMethod(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
        $this->assertDataBooleanStrictNativeValuesContract();
    }

    public function testIntegerMethod(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function testFloatMethod(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function testClampMethod(): void {
        $this->assertDataClampContract();
    }

    public function testDateMethod(): void {
        $this->assertDataDateContract();
    }

    public function testIntervalMethod(): void {
        $this->assertDataIntervalContract();
    }

    public function testUuidMethod(): void {
        $this->assertDataUuidContract();
    }

    public function testUlidMethod(): void {
        $this->assertDataUlidContract();
    }

    public function testEnumMethod(): void {
        $this->assertDataEnumContract();
        $this->assertDataEnumNestedContract();
    }

    public function testEnumsMethod(): void {
        $this->assertDataEnumsContract();
    }

    public function testArrayMethod(): void {
        $this->assertDataArrayContract();
        $this->assertDataArrayArrayableContract();
    }

    public function testCollectMethod(): void {
        $this->assertDataCollectContract();
        $this->assertDataCollectNestedContract();
    }

    public function testOnlyMethod(): void {
        $this->assertDataOnlyContract();
        $this->assertDataOnlyNestedContract();
    }

    public function testExceptMethod(): void {
        $this->assertDataExceptContract();
        $this->assertDataExceptNestedContract();
    }

    public function testNullValues(): void {
        $this->assertDataNullValuesContract();
        $this->assertDataNullValuesIgnoreDefaultsContract();
        $this->assertDataNestedNullValuesContract();
    }

    <<__Override>>
    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): \HackCompat\Support\InteractsWithData {
        return new InteractsWithDataSubject($data);
    }
}

final class InteractsWithDataSubject
    implements \HackCompat\Support\InteractsWithData {
    use InteractsWithData;

    public function __construct(private dict<arraykey, mixed> $attributes) {}

    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        return $keys is null || $keys === vec[]
            ? $this->attributes
            : self::selectInputPaths($this->attributes, $keys, $more);
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $key is null
            ? $this->attributes
            : DataPath::get($this->attributes, $key, $default);
    }
}

<<__EntryPoint>>
async function laravel_support_interacts_with_data_test(): Awaitable<void> {
    await (new SupportInteractsWithDataTest())->run();
}
