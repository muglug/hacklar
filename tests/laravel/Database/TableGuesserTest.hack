namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Console\Migrations\TableGuesser;

/**
 * Port of laravel/framework tests/Database/TableGuesserTest.php.
 *
 * guess() returns a nullable (table, create) tuple rather than an array.
 */
final class TableGuesserTest extends TestCase {
    private static function guess(string $migration): (string, bool) {
        return TableGuesser::guess($migration) as nonnull;
    }

    public function testMigrationIsProperlyParsed(): void {
        list($table, $create) = self::guess('create_users_table');
        self::assertSame('users', $table);
        self::assertTrue($create);

        list($table, $create) = self::guess('add_status_column_to_users_table');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) =
            self::guess('add_is_sent_to_crm_column_to_users_table');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) =
            self::guess('change_status_column_in_users_table');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) =
            self::guess('drop_status_column_from_users_table');
        self::assertSame('users', $table);
        self::assertFalse($create);
    }

    public function testMigrationIsProperlyParsedWithoutTableSuffix(): void {
        list($table, $create) = self::guess('create_users');
        self::assertSame('users', $table);
        self::assertTrue($create);

        list($table, $create) = self::guess('add_status_column_to_users');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) =
            self::guess('add_is_sent_to_crm_column_column_to_users');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) = self::guess('change_status_column_in_users');
        self::assertSame('users', $table);
        self::assertFalse($create);

        list($table, $create) = self::guess('drop_status_column_from_users');
        self::assertSame('users', $table);
        self::assertFalse($create);
    }
}

<<__EntryPoint>>
async function table_guesser_test(): Awaitable<void> {
    await (new TableGuesserTest())->run();
}
