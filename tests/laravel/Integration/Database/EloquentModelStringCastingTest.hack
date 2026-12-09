namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelStringCastingTest.php.
 *
 * The casting_table becomes the fixture DbtScCast over an in-memory SQLite
 * database; StringCasts extends it with Laravel's array, json and object
 * casts.
 *
 * Hack-forced differences:
 * - The columns are typed string fields, so the model is created from the
 *   JSON the casts would store; the casted values are read back through
 *   toArray() (getAttribute()/getOriginal() return the typed raw string).
 * - The object cast decodes to stdClass; it is compared by its
 *   properties.
 */
final class EloquentModelStringCastingTest extends TestCase {
    public async function testSavingCastedAttributesToDatabase(
    ): Awaitable<void> {
        $db = await integration_database();
        $model = await StringCasts::create(
            shape(
                'array_attributes' => self::json(dict['key1' => 'value1']),
                'json_attributes' =>
                    self::json(dict['json_key' => 'json_value']),
                'object_attributes' =>
                    self::json(dict['json_key' => 'json_value']),
            ),
            $db,
        );

        self::assertSame(
            '{"key1":"value1"}',
            $model->getOriginal(#array_attributes),
        );
        $array = $model->toArray();
        self::assertSame(
            dict['key1' => 'value1'],
            $array['array_attributes'] ?? null,
        );
        self::assertSame(
            dict['json_key' => 'json_value'],
            $array['json_attributes'] ?? null,
        );
        $object = $array['object_attributes'] ?? null;
        self::assertTrue($object is \stdClass);
        self::assertSame(
            'json_value',
            \get_object_vars($object as \stdClass)['json_key'] ?? null,
        );

        $fresh = await StringCasts::query($db)->firstOrFail();
        self::assertSame(
            dict['key1' => 'value1'],
            $fresh->toArray()['array_attributes'] ?? null,
        );
    }

    public async function testSavingCastedEmptyAttributesToDatabase(
    ): Awaitable<void> {
        $db = await integration_database();
        $model = await StringCasts::create(
            shape(
                'array_attributes' => '[]',
                'json_attributes' => '[]',
                'object_attributes' => '[]',
            ),
            $db,
        );

        self::assertSame('[]', $model->getOriginal(#array_attributes));
        $array = $model->toArray();
        self::assertSame(vec[], $array['array_attributes'] ?? null);
        self::assertSame(vec[], $array['json_attributes'] ?? null);
        self::assertSame(vec[], $array['object_attributes'] ?? null);
    }

    private static function json(mixed $value): string {
        return \json_encode($value) as string;
    }
}

final class StringCasts extends Models\DbtScCast {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'array_attributes' => 'array',
            'json_attributes' => 'json',
            'object_attributes' => 'object',
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_string_casting_test(
): Awaitable<void> {
    await (new EloquentModelStringCastingTest())->run();
}
