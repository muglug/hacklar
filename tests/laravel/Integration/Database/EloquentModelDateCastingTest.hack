namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelDateCastingTest.php.
 *
 * The test_model1 and test_model2 tables become the fixtures DbtDcModel1
 * and DbtDcModel2 (created_at only) over in-memory SQLite; the test models
 * extend them with their casts.
 *
 * Hack-forced differences:
 * - Date columns are ?string fields, so the assertInstanceOf Carbon checks
 *   and testCustomDateCastsAreComparedAsDatesForCarbonInstances, which
 *   assigns Carbon instances to them, are left out.
 * - A saved model reads its row back, so the bindings check reads the
 *   INSERT's bindings rather than the last query's.
 * - There is no freezeSecond(), so testDatesCanBeSerializedToArray checks
 *   that created_at serializes as an ISO-8601 string.
 */
final class EloquentModelDateCastingTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_dc_model1 (id INTEGER PRIMARY KEY AUTOINCREMENT, date_field DATE NULL, datetime_field DATETIME NULL, immutable_date_field DATE NULL, immutable_datetime_field DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_dc_model2 (id INTEGER PRIMARY KEY AUTOINCREMENT, date_field DATE NULL, datetime_field DATETIME NULL, immutable_date_field DATE NULL, immutable_datetime_field DATETIME NULL, created_at TIMESTAMP NULL)',
        ));
        return $db;
    }

    public async function testDatesAreCustomCastable(): Awaitable<void> {
        $db = await self::database();
        $user = await DbtDcTestModel1::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
            ),
            $db,
        );

        self::assertSame('2019-10', $user->toArray()['date_field'] ?? null);
        self::assertSame(
            '2019-10 10:15',
            $user->toArray()['datetime_field'] ?? null,
        );
    }

    public async function testDatesFormattedAttributeBindings(
    ): Awaitable<void> {
        $db = await self::database();
        $bindings = new Ref(vec[]);
        $db->listen($query ==> {
            if (Str\starts_with(Str\uppercase($query->sql), 'INSERT'))
                $bindings->value = $query->bindings;
        });

        await DbtDcTestModel1::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
                'immutable_date_field' => '2019-10-01',
                'immutable_datetime_field' => '2019-10-01 10:15',
            ),
            $db,
        );

        self::assertSame(
            vec[
                '2019-10-01',
                '2019-10-01 10:15:20',
                '2019-10-01',
                '2019-10-01 10:15',
            ],
            $bindings->value,
        );
    }

    public async function testDatesFormattedArrayAndJson(): Awaitable<void> {
        $db = await self::database();
        $user = await DbtDcTestModel1::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
                'immutable_date_field' => '2019-10-01',
                'immutable_datetime_field' => '2019-10-01 10:15',
            ),
            $db,
        );

        $expected = dict[
            'date_field' => '2019-10',
            'datetime_field' => '2019-10 10:15',
            'immutable_date_field' => '2019-10',
            'immutable_datetime_field' => '2019-10 10:15',
            'id' => 1,
        ];
        self::assertEquals($expected, $user->toArray());
        self::assertEquals($expected, \json_decode($user->toJson(), true));
    }

    public async function testCustomDateCastsAreComparedAsDatesForStringValues(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await DbtDcTestModel1::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
                'immutable_date_field' => '2019-10-01',
                'immutable_datetime_field' => '2019-10-01 10:15:20',
            ),
            $db,
        );

        $user->date_field = '2019-10-01';
        $user->datetime_field = '2019-10-01 10:15:20';
        $user->immutable_date_field = '2019-10-01';
        $user->immutable_datetime_field = '2019-10-01 10:15:20';

        $dirty = $user->getDirty();
        self::assertArrayNotHasKey('date_field', $dirty);
        self::assertArrayNotHasKey('datetime_field', $dirty);
        self::assertArrayNotHasKey('immutable_date_field', $dirty);
        self::assertArrayNotHasKey('immutable_datetime_field', $dirty);
    }

    public async function testDatesCanBeSerializedToArray(): Awaitable<void> {
        $db = await self::database();
        $user = await DbtDcTestModel2::create(
            shape(
                'date_field' => '2019-10-01',
                'datetime_field' => '2019-10-01 10:15:20',
                'immutable_date_field' => '2019-10-01',
                'immutable_datetime_field' => '2019-10-01 10:15:20',
            ),
            $db,
        );

        self::assertSame(vec['created_at', null], $user->getDates());
        await $user->refresh();

        $array = $user->attributesToArray();
        $createdAt = $array['created_at'] ?? null;
        self::assertTrue($createdAt is string);
        self::assertMatchesRegularExpression(
            '/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.000000Z$/',
            (string)$createdAt,
        );
        unset($array['created_at']);
        self::assertEquals(
            dict[
                'id' => $user->getKey(),
                'date_field' => '2019-10',
                'datetime_field' => '2019-10 10:15',
                'immutable_date_field' => '2019-10',
                'immutable_datetime_field' => '2019-10 10:15',
            ],
            $array,
        );
    }
}

final class DbtDcTestModel1 extends Models\DbtDcModel1 {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'date_field' => 'date:Y-m',
            'datetime_field' => 'datetime:Y-m H:i',
            'immutable_date_field' => 'date:Y-m',
            'immutable_datetime_field' => 'datetime:Y-m H:i',
        ];
    }
}

final class DbtDcTestModel2 extends Models\DbtDcModel2 {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'date_field' => 'date:Y-m',
            'datetime_field' => 'datetime:Y-m H:i',
            'immutable_date_field' => 'date:Y-m',
            'immutable_datetime_field' => 'datetime:Y-m H:i',
        ];
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_date_casting_test(
): Awaitable<void> {
    await (new EloquentModelDateCastingTest())->run();
}
