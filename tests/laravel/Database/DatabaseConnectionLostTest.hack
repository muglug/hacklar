namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\LostConnectionDetector;

/**
 * Port of laravel/framework tests/Database/DatabaseConnectionLostTest.php.
 *
 * PDOException becomes a plain exception carrying the driver message;
 * the detector reads only the message. The data provider is a loop.
 */
final class DatabaseConnectionLostTest extends TestCase {
    public function test_lost_connection_detector_matches_exception_message(
    ): void {
        $detector = new LostConnectionDetector();
        foreach (
            vec[
                'SQLSTATE[HY000]: General error: 7 SSL SYSCALL error: EOF detected',
                "SQLSTATE[HY000]: General error: 7 FATAL: server conn crashed?\nSSL SYSCALL error: EOF detected",
                "SQLSTATE[HY000]: General error: 7 FATAL: client_idle_timeout\nSSL SYSCALL error: EOF detected",
                'SQLSTATE[HY000] [2002] php_network_getaddresses: getaddrinfo failed: Try again',
                "SQLSTATE[08006] [7] connection to server at \"example.database.com\" (10.0.1.7), port 5432 failed: Connection refused\nIs the server running on that host and accepting TCP/IP connections? (Connection: pgsql, Host: example.database.com, Port: 5432, Database: forge, SQL: select * from \"cache\" where \"key\" in (illuminate:queue:restart))",
                'SQLSTATE[HY000]: General error: 2006 MySQL server has gone away',
                'SQLSTATE[08S01]: [Microsoft][ODBC Driver 17 for SQL Server]TCP Provider: Error code 0x68',
                'SQLSTATE[08S02]: [Microsoft][ODBC Driver 13 for SQL Server]SMux Provider: Physical connection is not usable [xFFFFFFFF]',
                'SQLSTATE[HY000]: General error: 1105 unknown: target: example.-.primary: vttablet: rpc error: code = Canceled desc = QueryList.TerminateAll(), elapsed time: 33.391648184s, killing connection ID 12345',
            ] as $message
        ) {
            self::assertTrue(
                $detector->causedByLostConnection(new \Exception($message)),
                $message,
            );
        }
    }

    public function test_lost_connection_detector_does_not_match_unrelated_eof_message(
    ): void {
        $detector = new LostConnectionDetector();

        self::assertFalse(
            $detector->causedByLostConnection(
                new \Exception('Unexpected EOF while parsing application data'),
            ),
        );
    }

    public function test_lost_connection_detector_can_detect_using_callback(
    ): void {
        $detector = new LostConnectionDetector();

        self::assertFalse(
            $detector->causedByLostConnection(new \Exception('Proxy hiccup')),
        );

        LostConnectionDetector::detectUsing(
            $e ==> Str\contains($e->getMessage(), 'Proxy hiccup'),
        );
        try {
            self::assertTrue(
                $detector->causedByLostConnection(
                    new \Exception('SQLSTATE[HY000]: Proxy hiccup'),
                ),
            );
            self::assertTrue(
                $detector->causedByLostConnection(new \Exception(
                    'SQLSTATE[HY000]: General error: 2006 MySQL server has gone away',
                )),
            );
            self::assertFalse(
                $detector->causedByLostConnection(
                    new \Exception('Syntax error'),
                ),
            );
        } finally {
            LostConnectionDetector::detectUsing(null);
        }

        self::assertFalse(
            $detector->causedByLostConnection(new \Exception('Proxy hiccup')),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_connection_lost_test(): Awaitable<void> {
    await (new DatabaseConnectionLostTest())->run();
}
