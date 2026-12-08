namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\Types\StringType;

/**
 * Port of laravel/framework tests/JsonSchema/StringTypeTest.php.
 *
 * Nothing is left out.
 */
final class StringTypeTest extends TestCase {

    public function test_it_sets_min_length(): void {
        $type = (new StringType())->min(5);

        self::assertEquals(
            dict[
                'type' => 'string',
                'minLength' => 5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_sets_max_length(): void {
        $type = (new StringType())->description('User handle')->max(10);

        self::assertEquals(
            dict[
                'type' => 'string',
                'description' => 'User handle',
                'maxLength' => 10,
            ],
            $type->toArray(),
        );
    }

    public function test_it_sets_pattern(): void {
        $type = (new StringType())->default('foo')->pattern('^foo.*$');

        self::assertEquals(
            dict[
                'type' => 'string',
                'default' => 'foo',
                'pattern' => '^foo.*$',
            ],
            $type->toArray(),
        );
    }

    public function test_it_sets_format(): void {
        $type = (new StringType())->default('foo')->format('date');

        self::assertEquals(
            dict[
                'type' => 'string',
                'default' => 'foo',
                'format' => 'date',
            ],
            $type->toArray(),
        );
    }

    public function test_it_sets_enum(): void {
        $type = (new StringType())->enum(vec['draft', 'published']);

        self::assertEquals(
            dict[
                'type' => 'string',
                'enum' => vec['draft', 'published'],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_string_type_test(): Awaitable<void> {
    await (new StringTypeTest())->run();
}
