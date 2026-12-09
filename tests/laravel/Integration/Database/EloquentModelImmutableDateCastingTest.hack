namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelImmutableDateCastingTest.php.
 *
 * The test_model_immutable table becomes the fixture DbtImmutable over an
 * in-memory SQLite database; the two test models extend it with their
 * casts.
 *
 * Hack-forced differences:
 * - Date columns are ?string fields, so the assertInstanceOf
 *   CarbonImmutable checks on the properties are left out; the casts
 *   decode to DateTimeImmutable, which toArray() serializes as checked.
 */
final class EloquentModelImmutableDateCastingTest extends TestCase {
    public async function testDatesAreImmutableCastable(): Awaitable<void> {
        $db = await integration_database();
        $model = await DbtImmutableModel::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
            ),
            $db,
        );

        self::assertSame(
            '2019-10-01T00:00:00.000000Z',
            $model->toArray()['date_field'] ?? null,
        );
        self::assertSame(
            '2019-10-01T10:15:20.000000Z',
            $model->toArray()['datetime_field'] ?? null,
        );
    }

    public async function testDatesAreImmutableAndCustomCastable(
    ): Awaitable<void> {
        $db = await integration_database();
        $model = await DbtCustomImmutableModel::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
            ),
            $db,
        );

        self::assertSame('2019-10', $model->toArray()['date_field'] ?? null);
        self::assertSame(
            '2019-10 10:15',
            $model->toArray()['datetime_field'] ?? null,
        );
    }
}

final class DbtImmutableModel extends Models\DbtImmutable {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'date_field' => 'immutable_date',
            'datetime_field' => 'immutable_datetime',
        ];
    }
}

final class DbtCustomImmutableModel extends Models\DbtImmutable {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'date_field' => 'immutable_date:Y-m',
            'datetime_field' => 'immutable_datetime:Y-m H:i',
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_immutable_date_casting_test(
): Awaitable<void> {
    await (new EloquentModelImmutableDateCastingTest())->run();
}
