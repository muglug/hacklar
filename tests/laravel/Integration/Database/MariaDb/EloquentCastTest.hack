namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use namespace App\Models;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/EloquentCastTest.php.
 *
 * It runs on a MariaDbConnection over the suite's MySQL server (see
 * MariaDbTestCase), in make test-mysql.
 *
 * The user is the generated DbtIntTsUser fixture: integer created_at and
 * updated_at columns with the "U" date format, which bin/models accepts
 * for integer timestamp columns. Upstream's three user models (a value
 * cast, an Attribute and mutators turning the integer into a Carbon) are
 * one typed model here; the timestamps read as the integers they store.
 * Carbon::setTestNow() becomes a test subclass whose freshTimestamp()
 * returns a fixed clock.
 *
 * Left out:
 * - testItCastTimestampsUpdatedByAMutator: it tests a setUpdatedAtAttribute
 *   mutator that ignores the write, which is PHP magic.
 */
final class EloquentCastTest extends MariaDbTestCase {
    public async function testItCastTimestampsCreatedByTheBuilderWhenTimeHasNotPassed(
    ): Awaitable<void> {
        $db = await self::db();
        IntTimestampUser::$now = new \DateTimeImmutable('@1700000000');
        $createdAt = 1700000000;

        $user = await IntTimestampUser::create(
            shape('email' => 'a@laravel.com'),
            $db,
        );
        self::assertSame($createdAt, $user->created_at);
        self::assertSame($createdAt, $user->updated_at);

        await $user->update(shape('email' => 'b@laravel.com'));

        self::assertSame($createdAt, $user->created_at);
        self::assertSame($createdAt, $user->updated_at);
        self::assertSame($createdAt, (await $user->fresh())?->updated_at);
    }

    public async function testItCastTimestampsCreatedByTheBuilderWhenTimeHasPassed(
    ): Awaitable<void> {
        $db = await self::db();
        IntTimestampUser::$now = new \DateTimeImmutable('@1700000000');
        $createdAt = 1700000000;

        $user = await IntTimestampUser::create(
            shape('email' => 'a@laravel.com'),
            $db,
        );
        self::assertSame($createdAt, $user->created_at);
        self::assertSame($createdAt, $user->updated_at);

        IntTimestampUser::$now = new \DateTimeImmutable('@1700000001');
        $updatedAt = 1700000001;
        await $user->update(shape('email' => 'b@laravel.com'));

        self::assertSame($createdAt, $user->created_at);
        self::assertSame($updatedAt, $user->updated_at);
        self::assertSame($updatedAt, (await $user->fresh())?->updated_at);
    }

    private static async function db(): Awaitable<Connection> {
        $db = await static::mariadb();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_int_ts_users');
        await $schema->create('dbt_int_ts_users', (Blueprint $table) ==> {
            $table->increments('id');
            $table->string('email')->unique();
            $table->integer('created_at');
            $table->integer('updated_at');
        });
        return $db;
    }
}

final class IntTimestampUser extends Models\DbtIntTsUser {
    public static ?\DateTimeImmutable $now = null;

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        return self::$now ?? parent::freshTimestamp();
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_eloquent_cast_test(
): Awaitable<void> {
    await (new EloquentCastTest())->run();
}
