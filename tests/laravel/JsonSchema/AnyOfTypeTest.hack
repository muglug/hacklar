namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\JsonSchema\JsonSchema as JsonSchemaContract;
use type Illuminate\JsonSchema\JsonSchema;

/**
 * Port of laravel/framework tests/JsonSchema/AnyOfTypeTest.php.
 *
 * Nothing is left out.
 */
final class AnyOfTypeTest extends TestCase {

    public function test_it_may_describe_any_of_multiple_schemas(): void {
        $type = JsonSchema::anyOf(vec[
            JsonSchema::string(),
            JsonSchema::integer(),
        ])->title('Identifier');

        self::assertEquals(
            dict[
                'title' => 'Identifier',
                'anyOf' => vec[
                    dict['type' => 'string'],
                    dict['type' => 'integer'],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_be_initialized_with_a_closure(): void {
        $type = JsonSchema::anyOf(
            (JsonSchemaContract $schema) ==> vec[
                $schema->string(),
                $schema->integer(),
            ],
        );

        self::assertEquals(
            dict[
                'anyOf' => vec[
                    dict['type' => 'string'],
                    dict['type' => 'integer'],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_be_nullable(): void {
        $type = JsonSchema::anyOf(vec[
            JsonSchema::string(),
            JsonSchema::integer(),
        ])->nullable();

        self::assertEquals(
            dict[
                'anyOf' => vec[
                    dict['type' => 'string'],
                    dict['type' => 'integer'],
                    dict['type' => 'null'],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_may_describe_object_unions(): void {
        $type = JsonSchema::anyOf(vec[
            JsonSchema::object(dict[
                'type' =>
                    JsonSchema::string()->enum(vec['article'])->required(),
                'title' => JsonSchema::string()->required(),
                'content' => JsonSchema::string()->required(),
            ]),
            JsonSchema::object(dict[
                'type' => JsonSchema::string()->enum(vec['image'])->required(),
                'url' => JsonSchema::string()->required(),
                'caption' => JsonSchema::string(),
            ]),
        ]);

        self::assertEquals(
            dict[
                'anyOf' => vec[
                    dict[
                        'type' => 'object',
                        'properties' => dict[
                            'type' => dict[
                                'type' => 'string',
                                'enum' => vec['article'],
                            ],
                            'title' => dict['type' => 'string'],
                            'content' => dict['type' => 'string'],
                        ],
                        'required' => vec['type', 'title', 'content'],
                    ],
                    dict[
                        'type' => 'object',
                        'properties' => dict[
                            'type' => dict[
                                'type' => 'string',
                                'enum' => vec['image'],
                            ],
                            'url' => dict['type' => 'string'],
                            'caption' => dict['type' => 'string'],
                        ],
                        'required' => vec['type', 'url'],
                    ],
                ],
            ],
            $type->toArray(),
        );
    }

}

<<__EntryPoint>>
async function laravel_json_schema_any_of_type_test(): Awaitable<void> {
    await (new AnyOfTypeTest())->run();
}
