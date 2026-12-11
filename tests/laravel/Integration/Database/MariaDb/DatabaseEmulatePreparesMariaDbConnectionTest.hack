namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/DatabaseEmulatePreparesMariaDbConnectionTest.php.
 *
 * Upstream reruns DatabaseMariaDbConnectionTest with PDO::ATTR_EMULATE_PREPARES.
 * The async MySQL client has no server-side prepared statements: it always
 * escapes bindings into the query text client side, which is what emulated
 * prepares do, so this reruns the same tests on the same connection.
 */
final class DatabaseEmulatePreparesMariaDbConnectionTest
    extends DatabaseMariaDbConnectionTest {}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_database_emulate_prepares_mariadb_connection_test(
): Awaitable<void> {
    await (new DatabaseEmulatePreparesMariaDbConnectionTest())->run();
}
