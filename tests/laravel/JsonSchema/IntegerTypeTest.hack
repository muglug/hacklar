namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/IntegerTypeTest.php.
 *
 * Nothing is left out.
 */
final class IntegerTypeTest extends TestCase {

    public function test_it_may_set_min_value(): void {
        $type = JsonSchema::integer()->title('Age')->min(5);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'title' => 'Age',
                'minimum' => 5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_max_value(): void {
        $type = JsonSchema::integer()->description('Max age')->max(10);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'description' => 'Max age',
                'maximum' => 10,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_default_value(): void {
        $type = JsonSchema::integer()->default(18);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'default' => 18,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_multiple_of(): void {
        $type = JsonSchema::integer()->multipleOf(5);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'multipleOf' => 5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_combine_multiple_of_with_min_and_max(): void {
        $type = JsonSchema::integer()->min(0)->max(100)->multipleOf(10);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'minimum' => 0,
                'maximum' => 100,
                'multipleOf' => 10,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_enum(): void {
        $type = JsonSchema::integer()->enum(vec[1, 2, 3]);

        self::assertEquals(
            dict[
                'type' => 'integer',
                'enum' => vec[1, 2, 3],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_integer_type_test(): Awaitable<void> {
    await (new IntegerTypeTest())->run();
}
