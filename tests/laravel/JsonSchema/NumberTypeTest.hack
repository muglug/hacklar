namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/NumberTypeTest.php.
 *
 * Nothing is left out.
 */
final class NumberTypeTest extends TestCase {

    public function test_it_may_set_min_value_as_float(): void {
        $type = JsonSchema::number()->title('Price')->min(5.5);

        self::assertEquals(
            dict[
                'type' => 'number',
                'title' => 'Price',
                'minimum' => 5.5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_min_value_as_int(): void {
        $type = JsonSchema::number()->title('Price')->min(5);

        self::assertEquals(
            dict[
                'type' => 'number',
                'title' => 'Price',
                'minimum' => 5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_max_value_as_float(): void {
        $type = JsonSchema::number()->description('Max price')->max(10.75);

        self::assertEquals(
            dict[
                'type' => 'number',
                'description' => 'Max price',
                'maximum' => 10.75,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_max_value_as_int(): void {
        $type = JsonSchema::number()->description('Max price')->max(10);

        self::assertEquals(
            dict[
                'type' => 'number',
                'description' => 'Max price',
                'maximum' => 10,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_default_value(): void {
        $type = JsonSchema::number()->default(9.99);

        self::assertEquals(
            dict[
                'type' => 'number',
                'default' => 9.99,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_multiple_of_as_float(): void {
        $type = JsonSchema::number()->multipleOf(0.5);

        self::assertEquals(
            dict[
                'type' => 'number',
                'multipleOf' => 0.5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_multiple_of_as_int(): void {
        $type = JsonSchema::number()->multipleOf(3);

        self::assertEquals(
            dict[
                'type' => 'number',
                'multipleOf' => 3,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_combine_multiple_of_with_min_and_max(): void {
        $type = JsonSchema::number()->min(0.0)->max(10.0)->multipleOf(0.25);

        self::assertEquals(
            dict[
                'type' => 'number',
                'minimum' => 0.0,
                'maximum' => 10.0,
                'multipleOf' => 0.25,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_enum(): void {
        $type = JsonSchema::number()->enum(vec[1, 2.5, 3]);

        self::assertEquals(
            dict[
                'type' => 'number',
                'enum' => vec[1, 2.5, 3],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_number_type_test(): Awaitable<void> {
    await (new NumberTypeTest())->run();
}
