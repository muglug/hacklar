namespace Hacklar\Test\Laravel\Integration\Database\MySql;

/**
 * Port of laravel/framework tests/Integration/Database/MySql/DatabaseEmulatePreparesMySqlConnectionTest.php.
 *
 * Upstream reruns DatabaseMySqlConnectionTest with PDO::ATTR_EMULATE_PREPARES.
 * The async MySQL client has no server-side prepared statements: it always
 * escapes bindings into the query text client side, which is what emulated
 * prepares do, so this reruns the same tests on the same connection.
 */
final class DatabaseEmulatePreparesMySqlConnectionTest
    extends DatabaseMySqlConnectionTest {}

<<__EntryPoint>>
async function laravel_integration_database_mysql_database_emulate_prepares_mysql_connection_test(
): Awaitable<void> {
    await (new DatabaseEmulatePreparesMySqlConnectionTest())->run();
}
