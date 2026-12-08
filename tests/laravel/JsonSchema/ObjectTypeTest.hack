namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\JsonSchema\JsonSchema as JsonSchemaContract;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/ObjectTypeTest.php.
 *
 * Nothing is left out.
 */
final class ObjectTypeTest extends TestCase {

    public function test_it_may_not_have_properties(): void {
        $type = JsonSchema::object()->title('Payload');

        self::assertEquals(
            dict[
                'type' => 'object',
                'title' => 'Payload',
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_be_initialized_with_a_closure_but_without_properties(
    ): void {
        $type = JsonSchema::object($_ ==> dict[])->title('Payload');

        self::assertEquals(
            dict[
                'type' => 'object',
                'title' => 'Payload',
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_have_properties(): void {
        $type = JsonSchema::object(dict[
            'age-a' => JsonSchema::integer()->min(0)->required(),
            'age-b' => JsonSchema::integer()->default(30)->max(45),
        ])->description('Root object');

        self::assertEquals(
            dict[
                'type' => 'object',
                'description' => 'Root object',
                'properties' => dict[
                    'age-a' => dict[
                        'type' => 'integer',
                        'minimum' => 0,
                    ],
                    'age-b' => dict[
                        'type' => 'integer',
                        'default' => 30,
                        'maximum' => 45,
                    ],
                ],
                'required' => vec['age-a'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_be_initialized_with_a_closure_but_may_have_properties(
    ): void {
        $type = JsonSchema::object(
            (JsonSchemaContract $schema) ==> dict[
                'age-a' => $schema->integer()->min(0)->required(),
                'age-b' => $schema->integer()->default(30)->max(45),
            ],
        )->description('Root object');

        self::assertEquals(
            dict[
                'type' => 'object',
                'description' => 'Root object',
                'properties' => dict[
                    'age-a' => dict[
                        'type' => 'integer',
                        'minimum' => 0,
                    ],
                    'age-b' => dict[
                        'type' => 'integer',
                        'default' => 30,
                        'maximum' => 45,
                    ],
                ],
                'required' => vec['age-a'],
            ],
            $type->toArray(),
        );
    }

    public function test_numeric_string_property_names_remain_strings_in_required_array(
    ): void {
        $type = JsonSchema::object(dict[
            '1' => JsonSchema::string()->required(),
            '4' => JsonSchema::string()->required(),
        ]);

        $array = $type->toArray();

        $required = ($array['required'] ?? null) as vec<_>;
        self::assertSame(vec['1', '4'], $required);
        self::assertTrue($required[0] is string);
        self::assertTrue($required[1] is string);
    }

    public function test_it_may_disable_additional_properties(): void {
        $type = JsonSchema::object()->default(dict['age' => 1])
            ->withoutAdditionalProperties();

        self::assertEquals(
            dict[
                'type' => 'object',
                'default' => dict['age' => 1],
                'additionalProperties' => false,
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_set_enum(): void {
        $type = JsonSchema::object()->enum(vec[
            dict['a' => 1],
            dict['a' => 2],
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'enum' => vec[
                    dict['a' => 1],
                    dict['a' => 2],
                ],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_object_type_test(): Awaitable<void> {
    await (new ObjectTypeTest())->run();
}
