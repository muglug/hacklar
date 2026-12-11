namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\MariaDbConnection;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/MariaDbTestCase.php.
 *
 * Upstream requires a MariaDB server. The VM services run MySQL 8.4 only,
 * so the MariaDB tests open a MariaDbConnection (MariaDB query and schema
 * grammars, processor and connection) over the suite's MySQL server, which
 * speaks the same protocol and shares the SQL these cases run. Each test
 * returns early on SQLite and runs in make test-mysql. Cases that need
 * MariaDB-only server features are left out in each file's header.
 */
abstract class MariaDbTestCase extends TestCase {
    protected static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    // A MariaDbConnection over the suite's MySQL test server.
    protected static async function mariadb(): Awaitable<MariaDbConnection> {
        $mysql = await \App\connect();
        $database = $mysql->getDatabaseName();
        return new MariaDbConnection(
            $mysql->getPdo(),
            $database,
            '',
            dict['driver' => 'mariadb', 'database' => $database],
        );
    }
}
