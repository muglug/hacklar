namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\{JsonSchema, Serializer};
use type Illuminate\JsonSchema\Types\{
    AnyOfType,
    ArrayType,
    BooleanType,
    IntegerType,
    NumberType,
    ObjectType,
    StringType,
    UnionType,
};

/**
 * Port of laravel/framework tests/JsonSchema/DeserializerTest.php.
 *
 * Nothing is left out.
 */
final class DeserializerTest extends TestCase {

    public function test_it_round_trips_a_type_built_with_the_factory(): void {
        $type = JsonSchema::object(dict[
            'name' => JsonSchema::string()->min(1)
                ->max(50)
                ->pattern('^[a-z]+$')
                ->required(),
            'age' => JsonSchema::integer()->min(0)->max(120)->default(18),
            'score' => JsonSchema::number()->min(0)->max(100)->multipleOf(0.5),
            'active' => JsonSchema::boolean()->default(true),
            'tags' => JsonSchema::array()->items(JsonSchema::string()->max(20))
                ->min(1)
                ->max(5)
                ->unique(),
            'meta' => JsonSchema::object(dict[
                'created' =>
                    JsonSchema::string()->format('date-time')->required(),
            ])->withoutAdditionalProperties(),
            'status' => JsonSchema::string()->enum(vec['draft', 'published'])
                ->nullable(),
        ])->title('User')
            ->description('A user payload');

        $array = Serializer::serialize($type);

        $rebuilt = JsonSchema::fromArray($array);

        self::assertInstanceOf(ObjectType::class, $rebuilt);
        self::assertSame($array, Serializer::serialize($rebuilt));
        self::assertEquals($type, $rebuilt);
    }

    public function test_it_maps_every_supported_type(): void {
        self::assertInstanceOf(
            ObjectType::class,
            JsonSchema::fromArray(dict['type' => 'object']),
        );
        self::assertInstanceOf(
            ArrayType::class,
            JsonSchema::fromArray(dict['type' => 'array']),
        );
        self::assertInstanceOf(
            StringType::class,
            JsonSchema::fromArray(dict['type' => 'string']),
        );
        self::assertInstanceOf(
            IntegerType::class,
            JsonSchema::fromArray(dict['type' => 'integer']),
        );
        self::assertInstanceOf(
            NumberType::class,
            JsonSchema::fromArray(dict['type' => 'number']),
        );
        self::assertInstanceOf(
            BooleanType::class,
            JsonSchema::fromArray(dict['type' => 'boolean']),
        );
    }

    public function test_it_applies_string_constraints(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'string',
            'minLength' => 2,
            'maxLength' => 8,
            'pattern' => '^foo.*$',
            'format' => 'email',
        ]);

        self::assertEquals(
            dict[
                'type' => 'string',
                'minLength' => 2,
                'maxLength' => 8,
                'pattern' => '^foo.*$',
                'format' => 'email',
            ],
            $type->toArray(),
        );
    }

    public function test_it_applies_integer_constraints(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'integer',
            'minimum' => 0,
            'maximum' => 100,
            'multipleOf' => 5,
        ]);

        self::assertInstanceOf(IntegerType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'integer',
                'minimum' => 0,
                'maximum' => 100,
                'multipleOf' => 5,
            ],
            $type->toArray(),
        );
    }

    public function test_it_applies_number_constraints_and_preserves_floats(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'number',
            'minimum' => 0.5,
            'maximum' => 9.9,
            'multipleOf' => 0.1,
        ]);

        self::assertInstanceOf(NumberType::class, $type);

        $array = $type->toArray();

        self::assertSame(0.5, $array['minimum'] ?? null);
        self::assertSame(9.9, $array['maximum'] ?? null);
        self::assertSame(0.1, $array['multipleOf'] ?? null);
    }

    public function test_it_applies_array_constraints_and_nested_items(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'array',
            'items' => dict['type' => 'string', 'maxLength' => 3],
            'minItems' => 1,
            'maxItems' => 4,
            'uniqueItems' => true,
        ]);

        self::assertInstanceOf(ArrayType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'array',
                'minItems' => 1,
                'maxItems' => 4,
                'items' => dict[
                    'type' => 'string',
                    'maxLength' => 3,
                ],
                'uniqueItems' => true,
            ],
            $type->toArray(),
        );
    }

    public function test_it_builds_nested_objects_and_marks_required_children(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'name' => dict['type' => 'string', 'minLength' => 1],
                'age' => dict['type' => 'integer', 'minimum' => 0],
                'address' => dict[
                    'type' => 'object',
                    'properties' => dict[
                        'city' => dict['type' => 'string'],
                    ],
                    'required' => vec['city'],
                ],
            ],
            'required' => vec['name'],
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'name' => dict['type' => 'string', 'minLength' => 1],
                    'age' => dict['type' => 'integer', 'minimum' => 0],
                    'address' => dict[
                        'type' => 'object',
                        'properties' => dict[
                            'city' => dict['type' => 'string'],
                        ],
                        'required' => vec['city'],
                    ],
                ],
                'required' => vec['name'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_preserves_numeric_string_property_names_when_marking_required(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                '1' => dict['type' => 'string'],
                '4' => dict['type' => 'string'],
            ],
            'required' => vec['1', '4'],
        ]);

        $array = $type->toArray();

        $required = ($array['required'] ?? null) as vec<_>;
        self::assertEquals(vec['1', '4'], $required);
        self::assertTrue($required[0] is string);
    }

    public function test_it_disallows_additional_properties_when_false(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'additionalProperties' => false,
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'additionalProperties' => false,
            ],
            $type->toArray(),
        );
    }

    public function test_it_normalizes_nullable_from_a_type_array(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => vec['string', 'null'],
            'minLength' => 1,
        ]);

        self::assertInstanceOf(StringType::class, $type);
        self::assertEquals(
            dict[
                'type' => vec['string', 'null'],
                'minLength' => 1,
            ],
            $type->toArray(),
        );
    }

    public function test_it_normalizes_nullable_from_an_any_of_null_branch(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'title' => 'Nickname',
            'anyOf' => vec[
                dict['type' => 'string', 'minLength' => 1],
                dict['type' => 'null'],
            ],
        ]);

        self::assertInstanceOf(StringType::class, $type);
        self::assertEquals(
            dict[
                'title' => 'Nickname',
                'minLength' => 1,
                'type' => vec['string', 'null'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_normalizes_nullable_from_a_one_of_null_branch(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'oneOf' => vec[
                dict['type' => 'null'],
                dict['type' => 'integer', 'minimum' => 0],
            ],
        ]);

        self::assertInstanceOf(IntegerType::class, $type);
        self::assertEquals(
            dict[
                'minimum' => 0,
                'type' => vec['integer', 'null'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_resolves_a_local_ref_against_defs(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'author' => dict['$ref' => '#/$defs/User'],
            ],
            'required' => vec['author'],
            '$defs' => dict[
                'User' => dict[
                    'type' => 'object',
                    'properties' => dict[
                        'name' => dict['type' => 'string'],
                    ],
                    'required' => vec['name'],
                ],
            ],
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'author' => dict[
                        'type' => 'object',
                        'properties' => dict[
                            'name' => dict['type' => 'string'],
                        ],
                        'required' => vec['name'],
                    ],
                ],
                'required' => vec['author'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_resolves_a_local_ref_against_definitions(): void {
        $type = JsonSchema::fromArray(dict[
            '$ref' => '#/definitions/Tag',
            'definitions' => dict[
                'Tag' => dict['type' => 'string', 'minLength' => 1],
            ],
        ]);

        self::assertInstanceOf(StringType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'string',
                'minLength' => 1,
            ],
            $type->toArray(),
        );
    }

    public function test_it_merges_sibling_keys_over_a_ref(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'handle' => dict[
                    '$ref' => '#/$defs/Name',
                    'description' => 'Overridden description',
                ],
            ],
            '$defs' => dict[
                'Name' => dict[
                    'type' => 'string',
                    'description' => 'Original description',
                    'minLength' => 1,
                ],
            ],
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'handle' => dict[
                        'description' => 'Overridden description',
                        'minLength' => 1,
                        'type' => 'string',
                    ],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_throws_for_an_unresolvable_ref(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    '$ref' => '#/$defs/Missing',
                    '$defs' => vec[],
                ]);
            },
            'Unable to resolve JSON Schema $ref [#/$defs/Missing].',
        );
    }

    public function test_it_throws_for_a_remote_ref(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    '$ref' => 'https://example.com/user.json',
                ]);
            },
            'Unable to resolve non-local JSON Schema $ref [https://example.com/user.json].',
        );
    }

    public function test_it_infers_object_type_from_properties(): void {
        $type = JsonSchema::fromArray(dict[
            'properties' => dict[
                'name' => dict['type' => 'string'],
            ],
        ]);

        self::assertInstanceOf(ObjectType::class, $type);
    }

    public function test_it_infers_array_type_from_items(): void {
        $type = JsonSchema::fromArray(dict[
            'items' => dict['type' => 'integer'],
        ]);

        self::assertInstanceOf(ArrayType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'array',
                'items' => dict['type' => 'integer'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_infers_scalar_type_from_a_homogeneous_enum(): void {
        self::assertInstanceOf(StringType::class, JsonSchema::fromArray(dict[
            'enum' => vec['draft', 'published'],
        ]));

        self::assertInstanceOf(IntegerType::class, JsonSchema::fromArray(dict[
            'enum' => vec[1, 2, 3],
        ]));

        self::assertInstanceOf(NumberType::class, JsonSchema::fromArray(dict[
            'enum' => vec[1, 2.5, 3],
        ]));

        self::assertInstanceOf(BooleanType::class, JsonSchema::fromArray(dict[
            'enum' => vec[true, false],
        ]));
    }

    public function test_it_applies_enum_and_default(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'string',
            'enum' => vec['draft', 'published'],
            'default' => 'draft',
        ]);

        self::assertEquals(
            dict[
                'type' => 'string',
                'default' => 'draft',
                'enum' => vec['draft', 'published'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_ignores_unknown_keywords(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'string',
            'minLength' => 1,
            '$schema' => 'https://json-schema.org/draft/2020-12/schema',
            '$comment' => 'ignore me',
            'readOnly' => true,
            'contentEncoding' => 'base64',
        ]);

        self::assertEquals(
            dict[
                'type' => 'string',
                'minLength' => 1,
            ],
            $type->toArray(),
        );
    }

    public function test_it_throws_when_the_type_cannot_be_determined(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'title' => 'Mystery',
                ]);
            },
            'Unable to determine the JSON Schema type for the given schema.',
        );
    }

    public function test_it_detects_a_circular_ref_instead_of_recursing(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'object',
                    'properties' => dict[
                        'children' => dict[
                            'type' => 'array',
                            'items' => dict['$ref' => '#/$defs/node'],
                        ],
                    ],
                    '$defs' => dict[
                        'node' => dict[
                            'type' => 'object',
                            'properties' => dict[
                                'children' => dict[
                                    'type' => 'array',
                                    'items' => dict['$ref' => '#/$defs/node'],
                                ],
                            ],
                        ],
                    ],
                ]);
            },
            'Circular JSON Schema $ref [#/$defs/node] detected.',
        );
    }

    public function test_it_resolves_the_same_ref_used_in_sibling_positions(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'home' => dict['$ref' => '#/$defs/address'],
                'work' => dict['$ref' => '#/$defs/address'],
            ],
            '$defs' => dict[
                'address' => dict[
                    'type' => 'object',
                    'properties' => dict['city' => dict['type' => 'string']],
                ],
            ],
        ]);

        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'home' => dict[
                        'type' => 'object',
                        'properties' =>
                            dict['city' => dict['type' => 'string']],
                    ],
                    'work' => dict[
                        'type' => 'object',
                        'properties' =>
                            dict['city' => dict['type' => 'string']],
                    ],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_deserializes_a_multi_type_union(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => vec['string', 'number', 'boolean'],
        ]);

        self::assertInstanceOf(UnionType::class, $type);
        self::assertSame(
            vec['string', 'number', 'boolean'],
            ($type as UnionType)->types(),
        );
        self::assertSame(
            dict['type' => vec['string', 'number', 'boolean']],
            $type->toArray(),
        );
    }

    public function test_it_deserializes_a_nullable_multi_type_union(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => vec['string', 'number', 'null'],
        ]);

        self::assertInstanceOf(UnionType::class, $type);
        self::assertSame(
            vec['string', 'number'],
            ($type as UnionType)->types(),
        );
        self::assertSame(
            dict['type' => vec['string', 'number', 'null']],
            $type->toArray(),
        );
    }

    public function test_it_does_not_treat_a_single_type_plus_null_as_a_union(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => vec['string', 'null'],
        ]);

        self::assertInstanceOf(StringType::class, $type);
        self::assertSame(
            dict['type' => vec['string', 'null']],
            $type->toArray(),
        );
    }

    public function test_it_dedupes_and_preserves_order_of_union_members(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => vec['number', 'string', 'number', 'boolean', 'string'],
        ]);

        self::assertInstanceOf(UnionType::class, $type);
        self::assertSame(
            vec['number', 'string', 'boolean'],
            ($type as UnionType)->types(),
        );
    }

    public function test_it_deserializes_a_union_nested_in_an_object_property(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'value' => dict['type' => vec['string', 'number']],
            ],
        ]);

        self::assertInstanceOf(ObjectType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'value' => dict['type' => vec['string', 'number']],
                ],
            ],
            $type->toArray(),
        );
    }

    public function test_it_deserializes_a_union_nested_in_array_items(): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'array',
            'items' => dict['type' => vec['string', 'integer', 'null']],
        ]);

        self::assertInstanceOf(ArrayType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'array',
                'items' => dict['type' => vec['string', 'integer', 'null']],
            ],
            $type->toArray(),
        );
    }

    public function test_it_deserializes_an_any_of_composition(): void {
        $type = JsonSchema::fromArray(dict[
            'title' => 'Identifier',
            'anyOf' => vec[
                dict['type' => 'string'],
                dict['type' => 'integer'],
            ],
        ]);

        self::assertInstanceOf(AnyOfType::class, $type);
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

    public function test_it_deserializes_a_nullable_any_of_composition(): void {
        $type = JsonSchema::fromArray(dict[
            'anyOf' => vec[
                dict['type' => 'string'],
                dict['type' => 'integer'],
                dict['type' => 'null'],
            ],
        ]);

        self::assertInstanceOf(AnyOfType::class, $type);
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

    public function test_it_deserializes_an_any_of_nested_in_an_object_property(
    ): void {
        $type = JsonSchema::fromArray(dict[
            'type' => 'object',
            'properties' => dict[
                'value' => dict[
                    'anyOf' => vec[
                        dict['type' => 'string'],
                        dict['type' => 'integer'],
                    ],
                ],
            ],
            'required' => vec['value'],
        ]);

        self::assertInstanceOf(ObjectType::class, $type);
        self::assertEquals(
            dict[
                'type' => 'object',
                'properties' => dict[
                    'value' => dict[
                        'anyOf' => vec[
                            dict['type' => 'string'],
                            dict['type' => 'integer'],
                        ],
                    ],
                ],
                'required' => vec['value'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_throws_for_an_unsupported_union_member(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => vec['string', 'wat'],
                ]);
            },
            'Unsupported JSON Schema type [wat] in a multi-type union.',
        );
    }

    public function test_it_throws_for_a_non_string_union_member(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => vec['string', 123],
                ]);
            },
            'Unsupported JSON Schema type [123] in a multi-type union.',
        );
    }

    public function test_it_throws_when_a_union_carries_type_specific_keywords(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => vec['array', 'string'],
                    'items' => dict['type' => 'integer'],
                ]);
            },
            'Type-specific keywords [items] are not supported on a multi-type JSON Schema union.',
        );
    }

    public function test_it_throws_for_a_boolean_property_schema(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'object',
                    'properties' => dict[
                        'meta' => true,
                    ],
                ]);
            },
            'Unable to represent the schema for property [meta]; boolean schemas are not supported.',
        );
    }

    public function test_it_throws_for_a_non_numeric_numeric_constraint(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'number',
                    'minimum' => 'oops',
                ]);
            },
            'The JSON Schema [minimum] constraint must be a number.',
        );
    }

    public function test_it_throws_for_a_non_integer_integer_constraint(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'integer',
                    'minimum' => 1.9,
                ]);
            },
            'The JSON Schema integer constraint [1.9] must be an integer.',
        );
    }

    public function test_it_throws_for_tuple_items(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'array',
                    'items' => vec[
                        dict['type' => 'string'],
                        dict['type' => 'integer'],
                    ],
                ]);
            },
            'Tuple and boolean JSON Schema "items" are not supported.',
        );
    }

    public function test_it_throws_when_a_union_branch_conflicts_with_sibling_keys(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'integer',
                    'anyOf' => vec[
                        dict['type' => 'string', 'minLength' => 3],
                        dict['type' => 'null'],
                    ],
                ]);
            },
            'Conflicting [type] between a "anyOf" branch and its sibling keys.',
        );
    }

    public function test_it_throws_for_an_unsupported_one_of_union(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'oneOf' => vec[
                        dict['type' => 'string'],
                        dict['type' => 'integer'],
                    ],
                ]);
            },
            'Only a nullable "oneOf" (a single schema plus a "null" branch) is supported.',
        );
    }

    public function test_it_throws_for_a_null_default(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict[
                    'type' => 'string',
                    'default' => null,
                ]);
            },
            'A null JSON Schema [default] is not supported.',
        );
    }

    public function test_it_resolves_the_root_ref_pointer(): void {
        // "#" resolves to the root, so a self-reference is detected as circular...
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::fromArray(dict['$ref' => '#']);
            },
            'Circular JSON Schema $ref [#] detected.',
        );
    }

    public function test_it_throws_for_unbounded_ref_chain(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                // Create a chain of local $refs deeper than MAX_REF_DEPTH (64)
                $defs = dict[];
                for ($i = 0; $i < 100; $i++) {
                    $defs['d'.$i] = dict['$ref' => '#/$defs/d'.($i + 1)];
                }
                $defs['d100'] = dict['type' => 'object'];

                JsonSchema::fromArray(dict[
                    '$defs' => $defs,
                    '$ref' => '#/$defs/d0',
                ]);
            },
            'The JSON Schema nests "$ref" beyond [64] levels.',
        );
    }

    public function test_it_allows_deep_but_bounded_ref_chains(): void {
        // Create a chain of local $refs within MAX_REF_DEPTH (64)
        $defs = dict[];
        for ($i = 0; $i < 60; $i++) {
            $defs['d'.$i] = dict['$ref' => '#/$defs/d'.($i + 1)];
        }
        $defs['d60'] = dict['type' => 'object'];

        $type = JsonSchema::fromArray(dict[
            '$defs' => $defs,
            '$ref' => '#/$defs/d0',
        ]);

        self::assertInstanceOf(ObjectType::class, $type);
    }

}

<<__EntryPoint>>
async function laravel_json_schema_deserializer_test(): Awaitable<void> {
    await (new DeserializerTest())->run();
}
