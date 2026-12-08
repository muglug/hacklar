namespace Hacklar\Test\Laravel\JsonSchema;

use namespace HH\Lib\{C, Dict, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Contracts\JsonSchema\JsonSchema as JsonSchemaContract;
use type Illuminate\JsonSchema\{JsonSchema, JsonSchemaTypeFactory};
use type Illuminate\JsonSchema\Types\ObjectType;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/JsonSchema/ValidationRulesTest.php.
 *
 * There is no Validator facade or container here, so each validator is
 * built directly with a translator that has no lines, as the upstream
 * setUp binds. Data providers are instance methods returning tuples.
 * Nothing is left out.
 */
type Properties = (function(
    JsonSchemaContract,
): dict<string, \Illuminate\JsonSchema\Types\Type>);

final class ValidationRulesTest extends TestCase {

    <<DataProvider('schemaCases')>>
    public function test_a_value_passes_or_fails_the_schema_it_was_declared_with(
        Properties $properties,
        dict<arraykey, mixed> $data,
        bool $passes,
    ): void {
        self::assertSame(
            $passes,
            $this->passes($this->strict($properties), $data),
        );
    }

    public function schemaCases(
    ): dict<string, (Properties, dict<arraykey, mixed>, bool)> {
        return dict[
            'required present' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->required()], dict['name' => 'Taylor'], true),
            'required missing' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->required()], dict[], false),
            'required null' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->required()], dict['name' => null], false),
            'optional missing' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()], dict[], true),
            'nullable null' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->nullable()->required()], dict['name' => null], true),
            'string given integer' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->required()], dict['name' => 5], false),
            'string too long' => tuple((JsonSchemaContract $s) ==> dict['name' => $s->string()->max(3)->required()], dict['name' => 'Taylor'], false),
            'string off pattern' => tuple((JsonSchemaContract $s) ==> dict['code' => $s->string()->pattern('^[A-Z]{3}$')->required()], dict['code' => 'ab/'], false),
            'string on pattern' => tuple((JsonSchemaContract $s) ==> dict['code' => $s->string()->pattern('^[A-Z]{3}$')->required()], dict['code' => 'LIS'], true),
            'string on an escaped slash pattern' => tuple((JsonSchemaContract $s) ==> dict['path' => $s->string()->pattern('^a\\/b$')->required()], dict['path' => 'a/b'], true),
            'date-time in RFC 3339' => tuple((JsonSchemaContract $s) ==> dict['at' => $s->string()->format('date-time')->required()], dict['at' => '2026-11-06T10:30:00.250+05:30'], true),
            'date-time in UTC' => tuple((JsonSchemaContract $s) ==> dict['at' => $s->string()->format('date-time')->required()], dict['at' => '2026-11-06T10:30:00Z'], true),
            'date-time as a relative phrase' => tuple((JsonSchemaContract $s) ==> dict['at' => $s->string()->format('date-time')->required()], dict['at' => 'tomorrow'], false),
            'date-time on an impossible day' => tuple((JsonSchemaContract $s) ==> dict['at' => $s->string()->format('date-time')->required()], dict['at' => '2026-02-30T10:30:00Z'], false),
            'email format' => tuple((JsonSchemaContract $s) ==> dict['email' => $s->string()->format('email')->required()], dict['email' => 'not-an-email'], false),
            'enum outside' => tuple((JsonSchemaContract $s) ==> dict['plan' => $s->string()->enum(vec['Basic', 'Pro'])->required()], dict['plan' => 'Gold'], false),
            'enum inside' => tuple((JsonSchemaContract $s) ==> dict['plan' => $s->string()->enum(vec['Basic', 'Pro'])->required()], dict['plan' => 'Pro'], true),
            'integer below minimum' => tuple((JsonSchemaContract $s) ==> dict['seats' => $s->integer()->min(1)->required()], dict['seats' => 0], false),
            'integer given float' => tuple((JsonSchemaContract $s) ==> dict['seats' => $s->integer()->required()], dict['seats' => 1.5], false),
            'integer given numeric string' => tuple((JsonSchemaContract $s) ==> dict['seats' => $s->integer()->required()], dict['seats' => '5'], true),
            'number given numeric string' => tuple((JsonSchemaContract $s) ==> dict['ratio' => $s->number()->required()], dict['ratio' => '0.5'], true),
            'boolean given string' => tuple((JsonSchemaContract $s) ==> dict['agree' => $s->boolean()->required()], dict['agree' => '1'], true),
            'number above maximum' => tuple((JsonSchemaContract $s) ==> dict['ratio' => $s->number()->max(1)->required()], dict['ratio' => 1.5], false),
            'boolean false' => tuple((JsonSchemaContract $s) ==> dict['agree' => $s->boolean()->required()], dict['agree' => false], true),
            'array too many items' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())->max(1)->required()], dict['tags' => vec['a', 'b']], false),
            'array with a bad item' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string()->enum(vec['a', 'b']))->required()], dict['tags' => vec['a', 'c']], false),
            'array given an object' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())->required()], dict['tags' => dict['x' => 'a']], false),
            'array with duplicates' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())->unique()->required()], dict['tags' => vec['a', 'a']], false),
            'object missing a nested key' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->required()], dict['address' => dict[]], false),
            'object with an unknown key' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->required()], dict['address' => dict['city' => 'Lisbon', 'admin' => true]], false),
            'optional empty string' => tuple((JsonSchemaContract $s) ==> dict['note' => $s->string()->enum(vec['a', 'b'])], dict['note' => ''], false),
            'empty string item' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())->required()], dict['tags' => vec['']], false),
            'optional nullable null' => tuple((JsonSchemaContract $s) ==> dict['note' => $s->string()->nullable()], dict['note' => null], true),
            'optional empty array' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())], dict['tags' => vec[]], true),
            'object valid' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->required()], dict['address' => dict['city' => 'Lisbon']], true),
            'required empty array' => tuple((JsonSchemaContract $s) ==> dict['tags' => $s->array()->items($s->string())->required()], dict['tags' => vec[]], false),
            'required empty object' => tuple((JsonSchemaContract $s) ==> dict['meta' => $s->object()->required()], dict['meta' => dict[]], false),
            'empty object given a key' => tuple((JsonSchemaContract $s) ==> dict['meta' => $s->object()->required()], dict['meta' => dict['admin' => true]], false),
            'optional object missing with a required key' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])], dict[], true),
            'optional object given with a missing key' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])], dict['address' => dict[]], false),
            'nullable object null with a required key' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->nullable()->required()], dict['address' => null], true),
            'required nested key given null' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->required()], dict['address' => dict['city' => null]], false),
            'required nested key given an empty string' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->required()])->required()], dict['address' => dict['city' => '']], false),
            'required nested key given an empty array' => tuple((JsonSchemaContract $s) ==> dict['order' => $s->object(dict['tags' => $s->array()->items($s->string())->required()])->required()], dict['order' => dict['tags' => vec[]]], false),
            'nullable nested key given null' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->nullable()->required()])->required()], dict['address' => dict['city' => null]], true),
            'nullable nested key missing' => tuple((JsonSchemaContract $s) ==> dict['address' => $s->object(dict['city' => $s->string()->nullable()->required()])->required()], dict['address' => dict['zip' => '1000']], false),
            'optional array of objects missing a required key' => tuple((JsonSchemaContract $s) ==> dict['people' => $s->array()->items($s->object(dict['age' => $s->integer()->required()]))], dict['people' => vec[dict['age' => 1], dict[]]], false),
        ];
    }

    public function test_an_any_of_value_passes_when_any_branch_matches(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'plan' => $s->anyOf(
                    vec[$s->string()->enum(vec['Basic', 'Pro']), $s->integer()],
                )
                    ->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['plan' => 'Pro']));
        self::assertTrue($this->passes($schema, dict['plan' => 3]));
        self::assertFalse($this->passes($schema, dict['plan' => 'Gold']));
        self::assertFalse($this->passes($schema, dict['plan' => null]));
    }

    public function test_a_multi_type_union_passes_any_of_its_types(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['id' => $s->union(vec['string', 'integer'])->required()],
        );

        self::assertTrue($this->passes($schema, dict['id' => 'abc']));
        self::assertTrue($this->passes($schema, dict['id' => 7]));
        self::assertFalse($this->passes($schema, dict['id' => vec['a']]));
    }

    public function test_property_names_with_a_dot_are_not_treated_as_nested_paths(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['v1.0' => $s->integer()->required()],
        );

        self::assertTrue($this->passes($schema, dict['v1.0' => 1]));
        self::assertFalse($this->passes($schema, dict['v1.0' => 'x']));
    }

    public function test_unique_items_refuses_equal_object_items(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'rows' => $s->array()
                    ->items($s->object(dict['a' => $s->integer()]))
                    ->unique()
                    ->required(),
            ],
        );

        self::assertFalse(
            $this->passes(
                $schema,
                dict['rows' => vec[dict['a' => 1], dict['a' => 1]]],
            ),
        );
        self::assertTrue(
            $this->passes(
                $schema,
                dict['rows' => vec[dict['a' => 1], dict['a' => 2]]],
            ),
        );
    }

    public function test_an_enum_of_objects_compares_values_structurally(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'point' => $s->object()
                    ->enum(vec[dict['x' => 1, 'y' => 2]])
                    ->required(),
            ],
        );

        self::assertTrue(
            $this->passes($schema, dict['point' => dict['y' => 2, 'x' => 1]]),
        );
        self::assertFalse(
            $this->passes($schema, dict['point' => dict['x' => 1, 'y' => 3]]),
        );
    }

    public function test_an_any_of_value_must_also_pass_a_sibling_enum(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'v' => $s->anyOf(vec[$s->string(), $s->integer()])
                    ->enum(vec['allowed', 7])
                    ->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['v' => 'allowed']));
        self::assertTrue($this->passes($schema, dict['v' => 7]));
        self::assertFalse($this->passes($schema, dict['v' => 'other']));
    }

    public function test_an_any_of_failure_uses_the_any_of_translation(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'v' => $s->anyOf(vec[$s->string(), $s->integer()])->required(),
            ],
        );

        $validator =
            self::validator(dict['v' => vec['a']], JsonSchema::rules($schema));

        self::assertSame(
            vec['validation.any_of'],
            $validator->errors()->get('v'),
        );
    }

    public function test_numeric_property_names_keep_their_own_rules(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['1' => $s->string(), '2' => $s->integer()->required()],
        );

        self::assertFalse($this->passes($schema, dict[2 => 'x']));
        self::assertTrue($this->passes($schema, dict[2 => 7]));
    }

    public function test_a_pattern_with_an_escaped_slash_matches_a_literal_slash(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['path' => $s->string()->pattern('^a\/b$')->required()],
        );

        self::assertTrue($this->passes($schema, dict['path' => 'a/b']));
        self::assertFalse($this->passes($schema, dict['path' => 'a\/b']));
    }

    public function test_a_pattern_with_an_escaped_backslash_before_a_slash_matches_a_backslash_and_a_slash(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['path' => $s->string()->pattern('^a\\\\/b$')->required()],
        );

        self::assertTrue($this->passes($schema, dict['path' => 'a\\/b']));
        self::assertFalse($this->passes($schema, dict['path' => 'a/b']));
    }

    public function test_a_pattern_with_an_unescaped_slash_matches_a_literal_slash(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['path' => $s->string()->pattern('^a/b/c$')->required()],
        );

        self::assertTrue($this->passes($schema, dict['path' => 'a/b/c']));
        self::assertFalse($this->passes($schema, dict['path' => 'a-b-c']));
    }

    public function test_it_accepts_a_type(): void {
        $schema = JsonSchema::object(
            (JsonSchemaContract $s) ==>
                dict['name' => $s->string()->required()],
        );

        self::assertTrue(
            self::validator(
                dict['name' => 'Taylor'],
                JsonSchema::rules($schema),
            )->passes(),
        );
        self::assertFalse(
            self::validator(dict[], JsonSchema::rules($schema))->passes(),
        );
    }

    public function test_it_keys_nested_rules_in_dot_notation(): void {
        $rules = JsonSchema::rules(JsonSchema::object(
            (JsonSchemaContract $s) ==> dict[
                'address' => $s->object(dict['city' => $s->string()]),
                'tags' => $s->array()->items($s->string()),
            ],
        ));

        self::assertSame(
            vec['address', 'address.city', 'tags', 'tags.*'],
            Vec\keys($rules),
        );
    }

    public function test_min_length(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['name' => $s->string()->min(3)->required()],
        );

        self::assertTrue($this->passes($schema, dict['name' => 'abc']));
        self::assertFalse($this->passes($schema, dict['name' => 'ab']));
    }

    public function test_number_minimum(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['ratio' => $s->number()->min(0.5)->required()],
        );

        self::assertTrue($this->passes($schema, dict['ratio' => 0.5]));
        self::assertFalse($this->passes($schema, dict['ratio' => 0.4]));
    }

    public function test_integer_maximum(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['seats' => $s->integer()->max(10)->required()],
        );

        self::assertTrue($this->passes($schema, dict['seats' => 10]));
        self::assertFalse($this->passes($schema, dict['seats' => 11]));
    }

    public function test_integer_multiple_of(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['seats' => $s->integer()->multipleOf(5)->required()],
        );

        self::assertTrue($this->passes($schema, dict['seats' => 15]));
        self::assertFalse($this->passes($schema, dict['seats' => 12]));
    }

    public function test_number_multiple_of(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['price' => $s->number()->multipleOf(0.25)->required()],
        );

        self::assertTrue($this->passes($schema, dict['price' => 1.75]));
        self::assertFalse($this->passes($schema, dict['price' => 1.8]));
    }

    public function test_min_items(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'tags' => $s->array()->items($s->string())->min(2)->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['tags' => vec['a', 'b']]));
        self::assertFalse($this->passes($schema, dict['tags' => vec['a']]));
    }

    public function test_unique_items_without_duplicates(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'tags' =>
                    $s->array()->items($s->string())->unique()->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['tags' => vec['a', 'b']]));
    }

    public function test_unique_items_compares_scalar_items_strictly(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'codes' =>
                    $s->array()->items($s->string())->unique()->required(),
            ],
        );

        self::assertTrue(
            $this->passes($schema, dict['codes' => vec['1', '01']]),
        );
        self::assertTrue(
            $this->passes($schema, dict['codes' => vec['1e3', '1000']]),
        );
        self::assertFalse(
            $this->passes($schema, dict['codes' => vec['01', '01']]),
        );
    }

    public function test_unique_items_compares_array_items_strictly(): void {
        $schema = dict[
            'type' => 'object',
            'properties' => dict[
                'rows' => dict[
                    'type' => 'array',
                    'items' => dict['type' => 'object'],
                    'uniqueItems' => true,
                ],
            ],
            'required' => vec['rows'],
        ];

        self::assertTrue(
            $this->passes(
                $schema,
                dict['rows' => vec[dict['code' => '1'], dict['code' => '01']]],
            ),
        );
        self::assertTrue(
            $this->passes(
                $schema,
                dict['rows' => vec[dict['code' => '7'], dict['code' => 7]]],
            ),
        );
        self::assertFalse(
            $this->passes($schema, dict[
                'rows' =>
                    vec[dict['a' => 1, 'b' => 2], dict['b' => 2, 'a' => 1]],
            ]),
        );
    }

    public function test_an_enum_of_arrays_compares_values_strictly(): void {
        $schema = dict[
            'type' => 'object',
            'properties' => dict[
                'size' => dict[
                    'enum' => vec[vec[10, 20], dict['w' => '1', 'h' => '2']],
                ],
            ],
            'required' => vec['size'],
        ];

        self::assertTrue($this->passes($schema, dict['size' => vec[10, 20]]));
        self::assertTrue(
            $this->passes(
                $schema,
                dict['size' => dict['h' => '2', 'w' => '1']],
            ),
        );
        self::assertFalse($this->passes($schema, dict['size' => true]));
        self::assertFalse(
            $this->passes(
                $schema,
                dict['size' => dict['w' => '01', 'h' => '2.0']],
            ),
        );
    }

    public function test_a_mixed_enum_compares_scalar_values_strictly(): void {
        $schema = dict[
            'type' => 'object',
            'properties' => dict[
                'filter' => dict['enum' => vec[vec['all'], true, 0, 1]],
            ],
            'required' => vec['filter'],
        ];

        self::assertTrue($this->passes($schema, dict['filter' => vec['all']]));
        self::assertTrue($this->passes($schema, dict['filter' => true]));
        self::assertTrue($this->passes($schema, dict['filter' => 0]));
        self::assertTrue($this->passes($schema, dict['filter' => 1]));
        self::assertFalse($this->passes($schema, dict['filter' => 'anything']));
        self::assertFalse($this->passes($schema, dict['filter' => '01']));
        self::assertFalse($this->passes($schema, dict['filter' => '1']));
        self::assertFalse($this->passes($schema, dict['filter' => false]));
    }

    public function test_exclusive_numeric_bounds(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['price' => $s->number()->required()],
        );
        $schema = self::setProperty($schema, 'price', 'exclusiveMinimum', 0);
        $schema = self::setProperty($schema, 'price', 'exclusiveMaximum', 100);

        self::assertTrue($this->passes($schema, dict['price' => 0.01]));
        self::assertTrue($this->passes($schema, dict['price' => 99]));
        self::assertFalse($this->passes($schema, dict['price' => 0]));
        self::assertFalse($this->passes($schema, dict['price' => 100]));
        self::assertFalse($this->passes($schema, dict['price' => -5]));
    }

    public function test_integer_enum(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['size' => $s->integer()->enum(vec[1, 2, 3])->required()],
        );

        self::assertTrue($this->passes($schema, dict['size' => 2]));
        self::assertFalse($this->passes($schema, dict['size' => 4]));
    }

    public function test_uuid_format(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['id' => $s->string()->format('uuid')->required()],
        );

        self::assertTrue(
            $this->passes(
                $schema,
                dict['id' => '3c8ff5cb-4bc1-457b-a477-1833c477b254'],
            ),
        );
        self::assertFalse($this->passes($schema, dict['id' => 'not-a-uuid']));
    }

    public function test_uri_and_url_formats(): void {
        foreach (vec['uri', 'url'] as $format) {
            $schema = $this->schema(
                (JsonSchemaContract $s) ==>
                    dict['link' => $s->string()->format($format)->required()],
            );

            self::assertTrue(
                $this->passes($schema, dict['link' => 'https://laravel.com']),
            );
            self::assertFalse(
                $this->passes($schema, dict['link' => 'laravel']),
            );
        }
    }

    public function test_email_format_with_a_valid_address(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['email' => $s->string()->format('email')->required()],
        );

        self::assertTrue(
            $this->passes($schema, dict['email' => 'taylor@laravel.com']),
        );
    }

    public function test_date_format(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['on' => $s->string()->format('date')->required()],
        );

        self::assertTrue($this->passes($schema, dict['on' => '2026-11-06']));
        self::assertFalse($this->passes($schema, dict['on' => '2026-02-30']));
        self::assertFalse($this->passes($schema, dict['on' => '06/11/2026']));
        self::assertFalse(
            $this->passes($schema, dict['on' => '2026-11-06T10:30:00Z']),
        );
    }

    public function test_unknown_format_adds_no_rule(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['host' => $s->string()->format('hostname')->required()],
        );

        self::assertTrue(
            $this->passes($schema, dict['host' => 'not a hostname']),
        );
    }

    public function test_annotations_add_no_rules(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'name' => $s->string()
                    ->title('Name')
                    ->description('The name.')
                    ->default('Taylor'),
            ],
        );
        $schema = self::setProperty($schema, 'name', 'examples', vec['Taylor']);

        self::assertTrue($this->passes($schema, dict[]));
        self::assertTrue($this->passes($schema, dict['name' => 'Abigail']));
        self::assertFalse($this->passes($schema, dict['name' => 5]));
    }

    public function test_required_nullable_rejects_missing_and_empty_string(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['note' => $s->string()->nullable()->required()],
        );

        self::assertFalse($this->passes($schema, dict[]));
        self::assertFalse($this->passes($schema, dict['note' => '']));
        self::assertTrue($this->passes($schema, dict['note' => 'text']));
    }

    public function test_optional_nullable_rejects_empty_string(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==>
                dict['note' => $s->string()->nullable()],
        );

        self::assertFalse($this->passes($schema, dict['note' => '']));
        self::assertTrue($this->passes($schema, dict[]));
    }

    public function test_optional_value_rejects_null(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict['note' => $s->string()],
        );

        self::assertFalse($this->passes($schema, dict['note' => null]));
    }

    public function test_nullable_any_of_accepts_null(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'plan' => $s->anyOf(vec[$s->string(), $s->integer()])
                    ->nullable()
                    ->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['plan' => null]));
        self::assertTrue($this->passes($schema, dict['plan' => 'Pro']));
        self::assertFalse($this->passes($schema, dict['plan' => vec['a']]));
        self::assertFalse($this->passes($schema, dict[]));
    }

    public function test_any_of_branch_checks_nested_objects(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'target' => $s->anyOf(vec[
                    $s->object(
                        dict['url' => $s->string()->format('url')->required()],
                    ),
                    $s->object(dict[
                        'email' => $s->string()->format('email')->required(),
                    ]),
                ])
                    ->required(),
            ],
        );

        self::assertTrue(
            $this->passes(
                $schema,
                dict['target' => dict['email' => 'taylor@laravel.com']],
            ),
        );
        self::assertFalse(
            $this->passes($schema, dict['target' => dict['email' => 'nope']]),
        );
    }

    public function test_nullable_union_accepts_null(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'id' => $s->union(vec['string', 'integer', 'null'])->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['id' => null]));
        self::assertTrue($this->passes($schema, dict['id' => 7]));
        self::assertFalse($this->passes($schema, dict['id' => vec['a']]));
    }

    public function test_union_applies_type_keywords_to_each_branch(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'id' => $s->union(vec['string', 'integer'])
                    ->enum(vec['a', 1])
                    ->required(),
            ],
        );

        self::assertTrue($this->passes($schema, dict['id' => 'a']));
        self::assertTrue($this->passes($schema, dict['id' => 1]));
        self::assertFalse($this->passes($schema, dict['id' => 'b']));
    }

    public function test_nested_object_allows_unknown_keys_unless_additional_properties_is_false(
    ): void {
        $open = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'address' => $s
                    ->object(dict['city' => $s->string()->required()])
                    ->required(),
            ],
        );
        $closed = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'address' => $s
                    ->object(dict['city' => $s->string()->required()])
                    ->withoutAdditionalProperties()
                    ->required(),
            ],
        );

        $data = dict['address' => dict['city' => 'Lisbon', 'admin' => true]];

        self::assertTrue($this->passes($open, $data));
        self::assertFalse($this->passes($closed, $data));
    }

    public function test_array_items_are_checked_against_nested_object_schemas(
    ): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> dict[
                'people' => $s->array()
                    ->items(
                        $s->object(
                            dict['age' => $s->integer()->min(0)->required()],
                        ),
                    )
                    ->required(),
            ],
        );

        self::assertTrue(
            $this->passes(
                $schema,
                dict['people' => vec[dict['age' => 1], dict['age' => 2]]],
            ),
        );
        self::assertFalse(
            $this->passes(
                $schema,
                dict['people' => vec[dict['age' => 1], dict['age' => -1]]],
            ),
        );
    }

    public function test_a_schema_within_the_node_limit_builds_rules(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> Dict\from_keys(
                Vec\map(
                    Vec\range(0, JsonSchema::MAX_NODES - 1),
                    $i ==> (string)$i,
                ),
                $_ ==> $s->string(),
            ),
        );

        self::assertCount(JsonSchema::MAX_NODES, JsonSchema::rules($schema));
    }

    public function test_a_schema_beyond_the_node_limit_is_refused(): void {
        $schema = $this->schema(
            (JsonSchemaContract $s) ==> Dict\from_keys(
                Vec\map(Vec\range(0, JsonSchema::MAX_NODES), $i ==> (string)$i),
                $_ ==> $s->string(),
            ),
        );

        try {
            JsonSchema::rules($schema);
        } catch (\InvalidArgumentException $e) {
            self::assertStringContainsString(
                'it expands beyond ['.JsonSchema::MAX_NODES.'] fragments',
                $e->getMessage(),
            );
            return;
        }

        self::fail(
            'Failed asserting that exception of type InvalidArgumentException is thrown.',
        );
    }

    // Build an object schema array from the given properties.
    protected function schema(Properties $properties): dict<string, mixed> {
        return (new ObjectType($properties(new JsonSchemaTypeFactory())))
            ->toArray();
    }

    // Build an object schema array with additional properties disabled on
    // every nested object.
    protected function strict(Properties $properties): dict<string, mixed> {
        return $this->withoutAdditionalProperties($this->schema($properties));
    }

    // Recursively set "additionalProperties" to false on every object
    // schema.
    protected function withoutAdditionalProperties(
        dict<string, mixed> $schema,
    ): dict<string, mixed> {
        $type = $schema['type'] ?? null;
        if (
            $type === 'object' ||
            ($type is vec<_> && C\contains($type, 'object'))
        ) {
            $schema['additionalProperties'] = false;

            $properties = $schema['properties'] ?? null;
            if ($properties is dict<_, _>) {
                $schema['properties'] = Dict\map(
                    $properties,
                    $property ==> $this->withoutAdditionalProperties(
                        $property as dict<_, _> |> self::stringKeys($$),
                    ),
                );
            }
        }

        $items = $schema['items'] ?? null;
        if ($items is dict<_, _>) {
            $schema['items'] =
                $this->withoutAdditionalProperties(self::stringKeys($items));
        }

        $anyOf = $schema['anyOf'] ?? null;
        if ($anyOf is vec<_>) {
            $schema['anyOf'] = Vec\map(
                $anyOf,
                $branch ==> $this->withoutAdditionalProperties(
                    self::stringKeys($branch as dict<_, _>),
                ),
            );
        }

        return $schema;
    }

    // Determine if the data passes the rules derived from the schema.
    protected function passes(
        dict<string, mixed> $schema,
        dict<arraykey, mixed> $data,
    ): bool {
        return self::validator($data, JsonSchema::rules($schema))->passes();
    }

    // A validator with no translation lines, as the upstream test binds.
    private static function validator(
        dict<arraykey, mixed> $data,
        dict<string, vec<\Hacklar\Rule>> $rules,
    ): Validator {
        return new Validator(
            new Translator(new ArrayLoader(), 'en'),
            $data,
            $rules,
        );
    }

    // A dict's keys as strings.
    private static function stringKeys(
        dict<arraykey, mixed> $value,
    ): dict<string, mixed> {
        return Dict\map_keys($value, $key ==> (string)$key);
    }

    // Set a nested schema value, as the upstream test's
    // $schema['properties'][$name][$key] = $value does.
    private static function setProperty(
        dict<string, mixed> $schema,
        string $name,
        string $key,
        mixed $value,
    ): dict<string, mixed> {
        $properties = ($schema['properties'] ?? null) as dict<_, _>;
        $property = $properties[$name] as dict<_, _>;
        $property[$key] = $value;
        $properties[$name] = $property;
        $schema['properties'] = $properties;
        return $schema;
    }
}

<<__EntryPoint>>
async function laravel_json_schema_validation_rules_test(): Awaitable<void> {
    await (new ValidationRulesTest())->run();
}
