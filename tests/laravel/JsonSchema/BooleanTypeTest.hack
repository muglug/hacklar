namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/BooleanTypeTest.php.
 *
 * Nothing is left out.
 */
final class BooleanTypeTest extends TestCase {

    public function test_serializes_as_boolean_with_metadata(): void {
        $type = JsonSchema::boolean()->title('Enabled')
            ->description('Feature flag');

        self::assertEquals(
            dict[
                'type' => 'boolean',
                'title' => 'Enabled',
                'description' => 'Feature flag',
            ],
            $type->toArray(),
        );
    }

    public function test_may_set_default_true_via_default(): void {
        $type = JsonSchema::boolean()->default(true);

        self::assertEquals(
            dict[
                'type' => 'boolean',
                'default' => true,
            ],
            $type->toArray(),
        );
    }

    public function test_may_set_default_false_via_default(): void {
        $type = JsonSchema::boolean()->default(false);

        self::assertEquals(
            dict[
                'type' => 'boolean',
                'default' => false,
            ],
            $type->toArray(),
        );
    }

    public function test_may_set_enum(): void {
        $type = JsonSchema::boolean()->enum(vec[true, false]);

        self::assertEquals(
            dict[
                'type' => 'boolean',
                'enum' => vec[true, false],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_boolean_type_test(): Awaitable<void> {
    await (new BooleanTypeTest())->run();
}
