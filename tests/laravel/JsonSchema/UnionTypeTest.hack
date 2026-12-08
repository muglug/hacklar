namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\{JsonSchema, Serializer};
use type Illuminate\JsonSchema\Types\UnionType;

/**
 * Port of laravel/framework tests/JsonSchema/UnionTypeTest.php.
 *
 * Nothing is left out.
 */
final class UnionTypeTest extends TestCase {

    public function test_serializes_as_a_type_array(): void {
        $type = JsonSchema::union(vec['string', 'number', 'boolean']);

        self::assertEquals(
            dict[
                'type' => vec['string', 'number', 'boolean'],
            ],
            $type->toArray(),
        );
    }

    public function test_serializes_with_metadata(): void {
        $type = JsonSchema::union(vec['string', 'number'])
            ->title('Value')
            ->description('A string or a number');

        self::assertEquals(
            dict[
                'type' => vec['string', 'number'],
                'title' => 'Value',
                'description' => 'A string or a number',
            ],
            $type->toArray(),
        );
    }

    public function test_dedupes_and_preserves_member_order(): void {
        $type = JsonSchema::union(
            vec['number', 'string', 'number', 'boolean', 'string'],
        );

        self::assertSame(vec['number', 'string', 'boolean'], $type->types());
        self::assertSame(
            dict['type' => vec['number', 'string', 'boolean']],
            $type->toArray(),
        );
    }

    public function test_appends_null_when_nullable(): void {
        $type = JsonSchema::union(vec['string', 'number'])->nullable();

        self::assertEquals(
            dict[
                'type' => vec['string', 'number', 'null'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_normalizes_a_null_member_into_nullability(): void {
        $type = JsonSchema::union(vec['string', 'number', 'null']);

        self::assertSame(vec['string', 'number'], $type->types());
        self::assertEquals(
            dict[
                'type' => vec['string', 'number', 'null'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_does_not_duplicate_null_when_already_nullable(
    ): void {
        $type = JsonSchema::union(vec['string', 'null'])->nullable();

        self::assertEquals(
            dict[
                'type' => vec['string', 'null'],
            ],
            $type->toArray(),
        );
    }

    public function test_it_rejects_an_unsupported_member_name(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::union(vec['string', 'wat']);
            },
            'Unsupported JSON Schema type [wat] in a multi-type union.',
        );
    }

    public function test_it_rejects_a_non_string_member(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                JsonSchema::union(vec['string', 123]);
            },
            'Unsupported JSON Schema type [123] in a multi-type union.',
        );
    }

    public function test_it_round_trips_a_union(): void {
        $schema = dict['type' => vec['string', 'number', 'boolean']];

        $type = JsonSchema::fromArray($schema);

        self::assertInstanceOf(UnionType::class, $type);
        self::assertSame($schema, Serializer::serialize($type));
        self::assertEquals(
            $type,
            JsonSchema::fromArray(Serializer::serialize($type)),
        );
    }

    public function test_it_round_trips_a_nullable_union(): void {
        $schema = dict['type' => vec['string', 'number', 'null']];

        $type = JsonSchema::fromArray($schema);

        self::assertInstanceOf(UnionType::class, $type);
        self::assertSame($schema, Serializer::serialize($type));
    }

}

<<__EntryPoint>>
async function laravel_json_schema_union_type_test(): Awaitable<void> {
    await (new UnionTypeTest())->run();
}
