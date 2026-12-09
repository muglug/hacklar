namespace Hacklar\Test\Laravel\Integration\Database\MySql;

use namespace App\Models;
use type Hacklar\{Comparison, JsonScalar, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Events\QueryExecuted;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MySql/DatabaseMySqlConnectionTest.php.
 *
 * The player table is the generated DbtPlayer model (dbt_player) on the
 * MySQL test connection; the file runs in make test-mysql. Laravel's
 * "json_col->path" string columns become the typed JSON-path API, with
 * the path as a vec of property names and array indexes:
 * where('json_col->rank', $op, $v) is whereJsonPath(#json_col,
 * vec['rank'], $v, $op), whereNull('json_col->a->b[0]') is
 * whereJsonNull(#json_col, vec['a', 'b', 0]) and an update of
 * 'json_col->foo[0]' is updateJsonPath(#json_col, vec['foo', 0], $v).
 *
 * Hack-forced differences:
 * - testLastInsertIdIsPreserved: query listeners are synchronous, so the
 *   listener cannot run a query of its own; it still runs between the
 *   insert and insertGetId() returning, and the async client returns the
 *   insert id with the statement's result.
 * - The table has an id column so the generated model has a key.
 */
<<__Sealed(DatabaseEmulatePreparesMySqlConnectionTest::class)>>
class DatabaseMySqlConnectionTest extends TestCase {
    <<DataProvider('floatComparisonsDataProvider')>>
    public async function testJsonFloatComparison(
        float $value,
        Comparison $operator,
        bool $shouldMatch,
    ): Awaitable<void> {
        $db = await static::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"rank":0.2}'),
        ]);

        self::assertSame(
            $shouldMatch,
            await Models\DbtPlayer::query($db)
                ->whereJsonPath(#json_col, vec['rank'], $value, $operator)
                ->exists(),
            'json_col->rank should '.
            ($shouldMatch ? '' : 'not ').
            'compare with '.
            (string)$value,
        );
    }

    public function floatComparisonsDataProvider(
    ): vec<(float, Comparison, bool)> {
        return vec[
            tuple(0.2, Comparison::EQ, true),
            tuple(0.2, Comparison::GT, false),
            tuple(0.2, Comparison::LT, false),
            tuple(0.1, Comparison::EQ, false),
            tuple(0.1, Comparison::LT, false),
            tuple(0.1, Comparison::GT, true),
            tuple(0.3, Comparison::EQ, false),
            tuple(0.3, Comparison::LT, true),
            tuple(0.3, Comparison::GT, false),
        ];
    }

    public async function testFloatValueStoredCorrectly(): Awaitable<void> {
        $db = await static::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('float_col' => 0.2),
        ]);

        self::assertEquals(
            0.2,
            await Models\DbtPlayer::query($db)->value(#float_col),
        );
    }

    <<DataProvider('jsonWhereNullDataProvider')>>
    public async function testJsonWhereNull(
        bool $expected,
        vec<arraykey> $key,
        mixed $value,
    ): Awaitable<void> {
        $db = await static::db();
        await self::insertJson($db, $value);

        self::assertSame(
            $expected,
            await Models\DbtPlayer::query($db)
                ->whereJsonNull(#json_col, $key)
                ->exists(),
        );
    }

    <<DataProvider('jsonWhereNullDataProvider')>>
    public async function testJsonWhereNotNull(
        bool $expected,
        vec<arraykey> $key,
        mixed $value,
    ): Awaitable<void> {
        $db = await static::db();
        await self::insertJson($db, $value);

        self::assertSame(
            !$expected,
            await Models\DbtPlayer::query($db)
                ->whereJsonNotNull(#json_col, $key)
                ->exists(),
        );
    }

    <<DataProvider('jsonWhereNullDataProvider')>>
    public async function testJsonWhereNullWithBinaryConnectionCollation(
        bool $expected,
        vec<arraykey> $key,
        mixed $value,
    ): Awaitable<void> {
        $db = await static::db();
        await self::insertJson($db, $value);

        await $db->statement(
            Sql::raw('set names utf8mb4 collate utf8mb4_0900_bin'),
        );

        self::assertSame(
            $expected,
            await Models\DbtPlayer::query($db)
                ->whereJsonNull(#json_col, $key)
                ->exists(),
        );
        self::assertSame(
            !$expected,
            await Models\DbtPlayer::query($db)
                ->whereJsonNotNull(#json_col, $key)
                ->exists(),
        );
    }

    // Laravel's jsonWhereNullDataProvider, with each "a->b[0]" key as a
    // path vec and the inserted document as a Hack container.
    public function jsonWhereNullDataProvider(
    ): dict<string, (bool, vec<arraykey>, mixed)> {
        $default = dict['value' => 123];
        return dict[
            'key not exists' => tuple(true, vec['invalid'], $default),
            'key exists and null' =>
                tuple(true, vec['value'], dict['value' => null]),
            'key exists and "null"' =>
                tuple(false, vec['value'], dict['value' => 'null']),
            'key exists and not null' =>
                tuple(false, vec['value'], dict['value' => false]),
            'nested key not exists' =>
                tuple(true, vec['nested', 'invalid'], $default),
            'nested key exists and null' => tuple(
                true,
                vec['nested', 'value'],
                dict['nested' => dict['value' => null]],
            ),
            'nested key exists and "null"' => tuple(
                false,
                vec['nested', 'value'],
                dict['nested' => dict['value' => 'null']],
            ),
            'nested key exists and not null' => tuple(
                false,
                vec['nested', 'value'],
                dict['nested' => dict['value' => false]],
            ),
            'array index not exists' =>
                tuple(false, vec[0], dict[1 => 'invalid']),
            'array index exists and null' => tuple(true, vec[0], vec[null]),
            'array index exists and "null"' =>
                tuple(false, vec[0], vec['null']),
            'array index exists and not null' =>
                tuple(false, vec[0], vec[false]),
            'nested array index not exists' => tuple(
                false,
                vec['nested', 0],
                dict['nested' => dict[1 => 'nested->invalid']],
            ),
            'nested array index exists and null' => tuple(
                true,
                vec['nested', 'value', 1],
                dict['nested' => dict['value' => vec[0, null]]],
            ),
            'nested array index exists and "null"' => tuple(
                false,
                vec['nested', 'value', 1],
                dict['nested' => dict['value' => vec[0, 'null']]],
            ),
            'nested array index exists and not null' => tuple(
                false,
                vec['nested', 'value', 1],
                dict['nested' => dict['value' => vec[0, false]]],
            ),
        ];
    }

    public async function testJsonPathUpdate(): Awaitable<void> {
        $db = await static::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"foo":["bar"]}'),
            shape('json_col' => '{"foo":["baz"]}'),
        ]);
        $updatedCount = await Models\DbtPlayer::query($db)
            ->whereJsonPath(#json_col, vec['foo', 0], 'baz')
            ->updateJsonPath(#json_col, vec['foo', 0], 'updated');
        self::assertSame(1, $updatedCount);
        self::assertTrue(
            await Models\DbtPlayer::query($db)
                ->whereJsonPath(#json_col, vec['foo', 0], 'updated')
                ->exists(),
        );
    }

    <<DataProvider('jsonContainsKeyDataProvider')>>
    public async function testWhereJsonContainsKey(
        int $count,
        vec<arraykey> $column,
    ): Awaitable<void> {
        $db = await static::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"foo":{"bar":["baz"]}}'),
            shape('json_col' => '{"foo":{"bar":false}}'),
            shape('json_col' => '{"foo":{}}'),
            shape('json_col' => '{"foo":[{"bar":"bar"},{"baz":"baz"}]}'),
            shape('json_col' => '{"bar":null}'),
        ]);

        self::assertSame(
            $count,
            await Models\DbtPlayer::query($db)
                ->whereJsonContainsKey(#json_col, $column)
                ->count(),
        );
    }

    // Laravel's jsonContainsKeyDataProvider; "json_col->foo->bar->0" names
    // the property "0", and "json_col->foo->bar[0]" the array index 0.
    public function jsonContainsKeyDataProvider(
    ): dict<string, (int, vec<arraykey>)> {
        return dict[
            'string key' => tuple(4, vec['foo']),
            'nested key exists' => tuple(2, vec['foo', 'bar']),
            'string key missing' => tuple(0, vec['none']),
            'integer key with arrow ' => tuple(0, vec['foo', 'bar', '0']),
            'integer key with braces' => tuple(2, vec['foo', 'bar', 0]),
            'integer key missing' => tuple(0, vec['foo', 'bar', 1]),
            'mixed keys' => tuple(1, vec['foo', 1, 'baz']),
            'null value' => tuple(1, vec['bar']),
        ];
    }

    public async function testWhereJsonOverlapsWithPath(): Awaitable<void> {
        $db = await static::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"languages":["en","de"]}'),
            shape('json_col' => '{"languages":["fr"]}'),
        ]);

        self::assertSame(
            1,
            await Models\DbtPlayer::query($db)
                ->whereJsonOverlaps(
                    #json_col,
                    vec['languages'],
                    vec['en', 'es'],
                )
                ->count(),
        );
        self::assertSame(
            1,
            await Models\DbtPlayer::query($db)
                ->whereJsonDoesntOverlap(
                    #json_col,
                    vec['languages'],
                    vec['en', 'es'],
                )
                ->count(),
        );
    }

    public async function testLastInsertIdIsPreserved(): Awaitable<void> {
        $db = await static::db();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_auto_id_table');
        await $schema->create('dbt_auto_id_table', (Blueprint $table) ==> {
            $table->id();
        });

        try {
            $callbackExecuted = new \HH\Lib\Ref(false);
            $db->listen((QueryExecuted $_event) ==> {
                $callbackExecuted->value = true;
            });

            $id = await Models\DbtAutoId::query($db)->insertGetId(shape());
            self::assertTrue(
                $callbackExecuted->value,
                'The query listener was not executed.',
            );
            self::assertEquals(1, $id);
        } finally {
            await $schema->drop('dbt_auto_id_table');
        }
    }

    public async function testLastCommitReadAfterWrite(): Awaitable<void> {
        $db = await static::db();
        $logBin = await $db->scalar(Sql::raw('select @@log_bin'));
        $gtidMode = await $db->scalar(Sql::raw('select @@global.gtid_mode'));
        if (
            $logBin === null ||
            $logBin === 0 ||
            $logBin === '0' ||
            $gtidMode !== 'ON'
        ) {
            // Commit IDs require log_bin = ON and gtid_mode = ON.
            return;
        }

        $first = await $db->getLastCommitId();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"commit":"read-after-write"}'),
        ]);
        $second = await $db->getLastCommitId();
        $merged = await $db->mergeCommitIds(vec[$second, $first]);

        self::assertNotSame($first, $second);
        self::assertSame($second, $merged);
        self::assertTrue(await $db->hasCommitId($first));
        self::assertTrue(await $db->hasCommitId($second));
        self::assertTrue(await $db->hasCommitId($merged));
        self::assertFalse(
            await $db->hasCommitId(
                'ffffffff-ffff-ffff-ffff-ffffffffffff:9223372036854775806',
            ),
        );
    }

    private static async function insertJson(
        Connection $db,
        mixed $value,
    ): Awaitable<void> {
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => \json_encode($value) as string),
        ]);
    }

    // A fresh player table on the MySQL test connection, as the upstream
    // afterRefreshingDatabase() builds it.
    protected static async function db(): Awaitable<Connection> {
        $db = await \App\connect();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_player');
        await $schema->create('dbt_player', (Blueprint $table) ==> {
            $table->id();
            $table->json('json_col')->nullable();
            $table->float('float_col')->nullable();
        });
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mysql_database_mysql_connection_test(
): Awaitable<void> {
    await (new DatabaseMySqlConnectionTest())->run();
}
