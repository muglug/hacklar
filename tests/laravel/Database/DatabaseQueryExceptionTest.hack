namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{DatabaseManager, QueryException};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Support\Facades\DB;

/**
 * Port of laravel/framework tests/Database/DatabaseQueryExceptionTest.php.
 *
 * getRawSql() resolves the connection through the DB facade as Laravel's
 * does; the test swaps in a DatabaseManager holding a real in-memory
 * SQLite connection named 'default' instead of a Connection double, so
 * the bindings are written in by the SQLite grammar. Connection details
 * are a typed shape, so the null entries of the upstream arrays are
 * written as nulls of the shape's fields.
 *
 * All cases are ported.
 */
final class DatabaseQueryExceptionTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        DB::clearResolvedInstance();
    }

    private static async function swapConnection(): Awaitable<void> {
        $manager = new DatabaseManager();
        $manager->add('default', await SQLiteConnector::open(':memory:'), null);
        DB::swap($manager);
    }

    public async function testIfItEmbedsBindingsIntoSql(): Awaitable<void> {
        await self::swapConnection();
        $exception = new QueryException(
            'default',
            'SELECT * FROM huehue WHERE a = ? and hue = ?',
            vec[1, 'br'],
            new \PDOException('Mock SQL error'),
        );

        self::assertSame(
            "SELECT * FROM huehue WHERE a = 1 and hue = 'br'",
            $exception->getRawSql(),
        );
    }

    public async function testIfItReturnsSameSqlWhenThereAreNoBindings(
    ): Awaitable<void> {
        await self::swapConnection();
        $sql = "SELECT * FROM huehue WHERE a = 1 and hue = 'br'";
        $exception = new QueryException(
            'default',
            $sql,
            vec[],
            new \PDOException('Mock SQL error'),
        );

        self::assertSame($sql, $exception->getRawSql());
    }

    public function testMessageIncludesConnectionInfo(): void {
        $exception = new QueryException(
            'mysql::read',
            'SELECT * FROM users',
            vec[],
            new \PDOException(
                'SQLSTATE[HY000] [2002] No such file or directory',
            ),
            shape(
                'driver' => 'mysql',
                'name' => 'mysql::read',
                'host' => '192.168.1.10',
                'port' => '3306',
                'database' => 'laravel_db',
                'unix_socket' => null,
            ),
        );

        $message = $exception->getMessage();
        self::assertStringContainsString('Host: 192.168.1.10', $message);
        self::assertStringContainsString('Port: 3306', $message);
        self::assertStringContainsString('Database: laravel_db', $message);
        self::assertStringContainsString('Connection: mysql::read', $message);
    }

    public function testMessageIncludesUnixSocket(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users',
            vec[],
            new \PDOException(
                'SQLSTATE[HY000] [2002] No such file or directory',
            ),
            shape(
                'driver' => 'mysql',
                'unix_socket' => '/tmp/mysql.sock',
                'database' => 'laravel_db',
            ),
        );

        $message = $exception->getMessage();
        self::assertStringContainsString('Socket: /tmp/mysql.sock', $message);
        self::assertStringContainsString('Database: laravel_db', $message);
        self::assertStringNotContainsString('Host:', $message);
    }

    public function testMessageHandlesArrayHosts(): void {
        $exception = new QueryException(
            'mysql::read',
            'SELECT * FROM users',
            vec[],
            new \PDOException(
                'SQLSTATE[HY000] [2002] No such file or directory',
            ),
            shape(
                'driver' => 'mysql',
                'host' => vec['192.168.1.10', '192.168.1.11'],
                'port' => '3306',
                'database' => 'laravel_db',
            ),
        );

        self::assertStringContainsString(
            'Host: 192.168.1.10, 192.168.1.11',
            $exception->getMessage(),
        );
    }

    public function testMessageHandlesEmptyConnectionInfo(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users',
            vec[],
            new \PDOException(
                'SQLSTATE[HY000] [2002] No such file or directory',
            ),
            shape(
                'driver' => 'mysql',
                'host' => '',
                'port' => '',
                'database' => '',
            ),
        );

        self::assertStringContainsString('Host: ,', $exception->getMessage());
        self::assertStringContainsString(
            'Database: ',
            $exception->getMessage(),
        );
    }

    public function testMessageForSqliteOnlyShowsDatabase(): void {
        $exception = new QueryException(
            'sqlite',
            'SELECT * FROM users',
            vec[],
            new \PDOException(
                'SQLSTATE[HY000]: General error: 1 no such table',
            ),
            shape(
                'driver' => 'sqlite',
                'name' => 'sqlite',
                'host' => null,
                'port' => null,
                'database' => '/path/to/database.sqlite',
                'unix_socket' => null,
            ),
        );

        $message = $exception->getMessage();
        self::assertStringContainsString(
            'Database: /path/to/database.sqlite',
            $message,
        );
        self::assertStringNotContainsString('Host:', $message);
        self::assertStringNotContainsString('Port:', $message);
    }

    public function testGetConnectionInfoReturnsConnectionInfo(): void {
        $connectionInfo = shape(
            'driver' => 'mysql',
            'name' => 'mysql::read',
            'host' => '192.168.1.10',
            'port' => '3306',
            'database' => 'laravel_db',
            'unix_socket' => null,
        );
        $exception = new QueryException(
            'mysql::read',
            'SELECT * FROM users',
            vec[],
            new \PDOException('Mock error'),
            $connectionInfo,
        );

        self::assertSame($connectionInfo, $exception->getConnectionDetails());
    }

    public function testBackwardCompatibilityWithoutConnectionInfo(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users WHERE id = ?',
            vec[1],
            new \PDOException('Mock SQL error'),
        );

        self::assertSame(
            'Mock SQL error (Connection: mysql, SQL: SELECT * FROM users WHERE id = 1)',
            $exception->getMessage(),
        );
        self::assertSame(shape(), $exception->getConnectionDetails());
    }

    public function testBindingsAreEmbeddedInTheMessageByDefault(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users WHERE email = ?',
            vec['foo@example.com'],
            new \PDOException('Mock SQL error'),
        );

        self::assertSame(
            'Mock SQL error (Connection: mysql, SQL: SELECT * FROM users WHERE email = foo@example.com)',
            $exception->getMessage(),
        );
    }

    public function testBindingsCanBeMaskedInTheMessage(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users WHERE email = ?',
            vec['foo@example.com'],
            new \PDOException('Mock SQL error'),
            shape(),
            null,
            true,
        );

        self::assertSame(
            'Mock SQL error (Connection: mysql, SQL: SELECT * FROM users WHERE email = ?)',
            $exception->getMessage(),
        );
    }

    public function testMaskingBindingsDoesNotAffectTheAccessors(): void {
        $exception = new QueryException(
            'mysql',
            'SELECT * FROM users WHERE email = ?',
            vec['foo@example.com'],
            new \PDOException('Mock SQL error'),
            shape(),
            null,
            true,
        );

        self::assertSame(vec['foo@example.com'], $exception->getBindings());
        self::assertSame(
            'SELECT * FROM users WHERE email = ?',
            $exception->getSql(),
        );
    }
}

<<__EntryPoint>>
async function database_query_exception_test(): Awaitable<void> {
    await (new DatabaseQueryExceptionTest())->run();
}
