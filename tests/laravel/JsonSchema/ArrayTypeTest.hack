namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/ArrayTypeTest.php.
 *
 * Nothing is left out.
 */
final class ArrayTypeTest extends TestCase {

    public function test_it_may_set_min_items(): void {
        $type = JsonSchema::array()->title('Tags')->min(1);

        self::assertEquals(
            dict[
                'type' => 'array',
                'title' => 'Tags',
                'minItems' => 1,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_max_items(): void {
        $type = JsonSchema::array()->description('A list of tags')->max(10);

        self::assertEquals(
            dict[
                'type' => 'array',
                'description' => 'A list of tags',
                'maxItems' => 10,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_items_type(): void {
        $type = JsonSchema::array()->items(JsonSchema::string()->max(20));

        self::assertEquals(
            dict[
                'type' => 'array',
                'items' => dict[
                    'type' => 'string',
                    'maxLength' => 20,
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_default_value(): void {
        $type = JsonSchema::array()->default(vec['a', 'b']);

        self::assertEquals(
            dict[
                'type' => 'array',
                'default' => vec['a', 'b'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_unique_items(): void {
        $type = JsonSchema::array()->items(JsonSchema::string())->unique();

        self::assertEquals(
            dict[
                'type' => 'array',
                'items' => dict[
                    'type' => 'string',
                ],
                'uniqueItems' => true,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_unset_unique_items(): void {
        $type = JsonSchema::array()->unique()->unique(false);

        self::assertEquals(
            dict[
                'type' => 'array',
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_combine_unique_items_with_min_and_max(): void {
        $type = JsonSchema::array()->min(1)->max(5)->unique();

        self::assertEquals(
            dict[
                'type' => 'array',
                'minItems' => 1,
                'maxItems' => 5,
                'uniqueItems' => true,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_enum(): void {
        $type = JsonSchema::array()->enum(vec[
            vec['a'],
            vec['b', 'c'],
        ]);

        self::assertEquals(
            dict[
                'type' => 'array',
                'enum' => vec[
                    vec['a'],
                    vec['b', 'c'],
                ],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_array_type_test(): Awaitable<void> {
    await (new ArrayTypeTest())->run();
}
