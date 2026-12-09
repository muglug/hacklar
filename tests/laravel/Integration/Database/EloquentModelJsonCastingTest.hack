namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelJsonCastingTest.php.
 *
 * The json_casts table becomes the fixture DbtJcCast over an in-memory
 * SQLite database; JsonCast extends it with Laravel's casts.
 *
 * Hack-forced differences:
 * - The columns are typed ?string fields holding the stored JSON, so the
 *   model is created from that JSON and the casted values are read back
 *   through toArray().
 * - The json cast of a JSON string scalar decodes it, so
 *   testStringsAreCastable stores the strings JSON-encoded, as Laravel's
 *   cast does on set.
 * - The collection cast decodes to a Support Collection, which toArray()
 *   serializes to its array.
 */
final class EloquentModelJsonCastingTest extends TestCase {
    public async function testStringsAreCastable(): Awaitable<void> {
        $db = await integration_database();
        $object = await JsonCast::create(
            shape(
                'basic_string_as_json_field' => self::json('this is a string'),
                'json_string_as_json_field' => self::json('{"key1":"value1"}'),
            ),
            $db,
        );

        $array = $object->toArray();
        self::assertSame(
            'this is a string',
            $array['basic_string_as_json_field'] ?? null,
        );
        self::assertSame(
            '{"key1":"value1"}',
            $array['json_string_as_json_field'] ?? null,
        );
    }

    public async function testArraysAreCastable(): Awaitable<void> {
        $db = await integration_database();
        $object = await JsonCast::create(
            shape(
                'array_as_json_field' => self::json(dict['key1' => 'value1']),
            ),
            $db,
        );

        self::assertSame(
            dict['key1' => 'value1'],
            $object->toArray()['array_as_json_field'] ?? null,
        );
    }

    public async function testObjectsAreCastable(): Awaitable<void> {
        $db = await integration_database();
        $user = await JsonCast::create(
            shape(
                'object_as_json_field' => self::json(dict['key1' => 'value1']),
            ),
            $db,
        );

        $object = $user->toArray()['object_as_json_field'] ?? null;
        self::assertTrue($object is \stdClass);
        self::assertSame(
            'value1',
            \get_object_vars($object as \stdClass)['key1'] ?? null,
        );
    }

    public async function testCollectionsAreCastable(): Awaitable<void> {
        $db = await integration_database();
        $user = await JsonCast::create(
            shape(
                'collection_as_json_field' =>
                    self::json(dict['key1' => 'value1']),
            ),
            $db,
        );

        self::assertSame(
            dict['key1' => 'value1'],
            $user->toArray()['collection_as_json_field'] ?? null,
        );
    }

    private static function json(mixed $value): string {
        return \json_encode($value) as string;
    }
}

final class JsonCast extends Models\DbtJcCast {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'basic_string_as_json_field' => 'json',
            'json_string_as_json_field' => 'json',
            'array_as_json_field' => 'array',
            'object_as_json_field' => 'object',
            'collection_as_json_field' => 'collection',
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_json_casting_test(
): Awaitable<void> {
    await (new EloquentModelJsonCastingTest())->run();
}
