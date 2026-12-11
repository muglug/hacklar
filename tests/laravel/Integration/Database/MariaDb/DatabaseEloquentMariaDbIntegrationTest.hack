namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use namespace App\Models;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/DatabaseEloquentMariaDbIntegrationTest.php.
 *
 * The user model is the generated DbtMyiUser (dbt_myi_users), shared with
 * the MySQL port, on a MariaDbConnection over the suite's MySQL server (see
 * MariaDbTestCase); the file runs in make test-mysql.
 *
 * Hack-forced difference: createOrFirst()'s attributes are the typed insert
 * shape, which needs the required email, so the last case passes the
 * email with the attributes and lets the values override the name.
 */
final class DatabaseEloquentMariaDbIntegrationTest extends MariaDbTestCase {
    public async function testCreateOrFirst(): Awaitable<void> {
        $db = await self::db();
        $user1 = await Models\DbtMyiUser::query($db)
            ->createOrFirst(shape('email' => 'taylorotwell@gmail.com'));

        self::assertSame('taylorotwell@gmail.com', $user1->email);
        self::assertNull($user1->name);

        $user2 = await Models\DbtMyiUser::query($db)->createOrFirst(
            shape('email' => 'taylorotwell@gmail.com'),
            shape('name' => 'Taylor Otwell'),
        );

        self::assertEquals($user1->id, $user2->id);
        self::assertSame('taylorotwell@gmail.com', $user2->email);
        self::assertNull($user2->name);

        $user3 = await Models\DbtMyiUser::query($db)->createOrFirst(
            shape('email' => 'abigailotwell@gmail.com'),
            shape('name' => 'Abigail Otwell'),
        );

        self::assertNotEquals($user3->id, $user1->id);
        self::assertSame('abigailotwell@gmail.com', $user3->email);
        self::assertSame('Abigail Otwell', $user3->name);

        $user4 = await Models\DbtMyiUser::query($db)->createOrFirst(
            shape('name' => 'Dries Vints', 'email' => 'nuno@laravel.com'),
            shape('name' => 'Nuno Maduro'),
        );

        self::assertSame('Nuno Maduro', $user4->name);
    }

    public async function testCreateOrFirstWithinTransaction(
    ): Awaitable<void> {
        $db = await self::db();
        $user1 = await Models\DbtMyiUser::query($db)
            ->createOrFirst(shape('email' => 'taylor@laravel.com'));

        await $db->transaction(async $tx ==> {
            $user2 = await Models\DbtMyiUser::query($tx)->createOrFirst(
                shape('email' => 'taylor@laravel.com'),
                shape('name' => 'Taylor Otwell'),
            );

            self::assertEquals($user1->id, $user2->id);
            self::assertSame('taylor@laravel.com', $user2->email);
            self::assertNull($user2->name);
        });
    }

    private static async function db(): Awaitable<Connection> {
        $db = await static::mariadb();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_myi_users');
        await $schema->create('dbt_myi_users', (Blueprint $table) ==> {
            $table->id();
            $table->string('name')->nullable();
            $table->string('email')->unique();
            $table->timestamps();
        });
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_database_eloquent_mariadb_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentMariaDbIntegrationTest())->run();
}
