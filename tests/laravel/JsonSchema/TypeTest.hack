namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\JsonSchema\JsonSchema as JsonSchemaContract;
use type Illuminate\JsonSchema\JsonSchema;

enum TypeTestIntBackedEnum: int {
    One = 1;
    Two = 2;
}

enum TypeTestStringBackedEnum: string {
    One = 'one';
    Two = 'two';
}

/**
 * Port of laravel/framework tests/JsonSchema/TypeTest.php.
 *
 * The upstream tests check the schemas against opis/json-schema; there is
 * no JSON Schema validator for Hack, so the two data-provider tests
 * (test_produces_valid_json_schemas and test_produces_invalid_json_schemas)
 * and the validator assertions in test_required_may_be_unset and
 * test_nullable_may_be_unset are left out. Laravel's enum() also takes a
 * BackedEnum class name; Hack cannot list an enum's cases from a plain
 * string, so the three tests that pass a non-enum, unknown or unit enum
 * class are left out (test_throws_with_invalid_enum_string,
 * test_throws_with_not_an_enum_class, test_throws_with_unit_enum_class), and test_enum_takes_the_values_of_a_hack_enum covers
 * enum(Enum::getValues()) instead. Hack nowdocs keep their indentation, so
 * the expected JSON starts at the first column, and Hack casts only
 * primitives with (string), so the Stringable test calls __toString().
 */
final class TypeTest extends TestCase {

    public function test_as_a_array_representation(): void {
        $type = JsonSchema::object(dict[
            'age' => JsonSchema::integer()->min(0)->required(),
        ])->title('User')
            ->description('User payload')
            ->default(dict['age' => 20]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'title' => 'User',
                'description' => 'User payload',
                'default' => dict['age' => 20],
                'properties' => dict[
                    'age' => dict[
                        'type' => 'integer',
                        'minimum' => 0,
                    ],
                ],
                'required' => vec['age'],
            ],
            $type->toArray(),
        );
    }

    public function test_does_have_a_string_representation(): void {
        $type = JsonSchema::object(dict[
            'age' => JsonSchema::integer()->min(0)->required(),
        ])->title('User');

        self::assertSame(
            <<<'JSON'
{
    "title": "User",
    "properties": {
        "age": {
            "minimum": 0,
            "type": "integer"
        }
    },
    "type": "object",
    "required": [
        "age"
    ]
}
JSON
            ,
            $type->toString(),
        );
    }

    public function test_does_have_a_stringable_representation(): void {
        $type = JsonSchema::object(dict[
            'age' => JsonSchema::integer()->min(0)->required(),
        ])->description('Payload');

        self::assertSame(
            <<<'JSON'
{
    "description": "Payload",
    "properties": {
        "age": {
            "minimum": 0,
            "type": "integer"
        }
    },
    "type": "object",
    "required": [
        "age"
    ]
}
JSON
            ,
            $type->__toString(),
        );
    }

    public function test_types_in_object_schema(): void {
        $schema = JsonSchema::object(
            (JsonSchemaContract $schema) ==> dict[
                'name' => $schema->string()->required(),
                'age' => $schema->integer()->min(0),
            ],
        );

        self::assertInstanceOf(JsonSchema::class, $schema);
    }

    public function test_required_may_be_unset(): void {
        $schema = JsonSchema::object(dict[
            'name' => JsonSchema::string()->required()->required(false),
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'name' => dict[
                        'type' => 'string',
                    ],
                ],
            ],
            $schema->toArray(),
        );

    }

    public function test_nullable_may_be_unset(): void {
        $schema = JsonSchema::string()->nullable()->nullable(false);

        self::assertEquals(
            dict[
                'type' => 'string',
            ],
            $schema->toArray(),
        );

    }

    public function test_enum_takes_the_values_of_a_hack_enum(): void {
        self::assertEquals(
            dict[
                'type' => 'string',
                'enum' => vec['one', 'two'],
            ],
            JsonSchema::string()->enum(TypeTestStringBackedEnum::getValues())
                ->toArray(),
        );

        self::assertEquals(
            dict[
                'type' => 'integer',
                'enum' => vec[1, 2],
            ],
            JsonSchema::integer()->enum(TypeTestIntBackedEnum::getValues())
                ->toArray(),
        );
    }
}

<<__EntryPoint>>
async function laravel_json_schema_type_test(): Awaitable<void> {
    await (new TypeTest())->run();
}
