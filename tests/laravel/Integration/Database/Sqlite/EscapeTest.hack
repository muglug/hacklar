namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/EscapeTest.php.
 *
 * The app's db manager becomes an in-memory SQLite connection.
 */
final class EscapeTest extends TestCase {
    public async function testEscapeInt(): Awaitable<void> {
        $db = await self::db();
        self::assertSame('42', $db->escape(42));
        self::assertSame('-6', $db->escape(-6));
    }

    public async function testEscapeFloat(): Awaitable<void> {
        $db = await self::db();
        self::assertSame('3.14159', $db->escape(3.14159));
        self::assertSame('-3.14159', $db->escape(-3.14159));
    }

    public async function testEscapeBool(): Awaitable<void> {
        $db = await self::db();
        self::assertSame('1', $db->escape(true));
        self::assertSame('0', $db->escape(false));
    }

    public async function testEscapeNull(): Awaitable<void> {
        $db = await self::db();
        self::assertSame('null', $db->escape(null));
        self::assertSame('null', $db->escape(null, true));
    }

    public async function testEscapeBinary(): Awaitable<void> {
        $db = await self::db();
        self::assertSame(
            "x'dead00beef'",
            $db->escape(\hex2bin('dead00beef'), true),
        );
    }

    public async function testEscapeString(): Awaitable<void> {
        $db = await self::db();
        self::assertSame("'2147483647'", $db->escape('2147483647'));
        self::assertSame("'true'", $db->escape('true'));
        self::assertSame("'false'", $db->escape('false'));
        self::assertSame("'null'", $db->escape('null'));
        self::assertSame("'Hello''World'", $db->escape("Hello'World"));
    }

    public async function testEscapeStringInvalidUtf8(): Awaitable<void> {
        $db = await self::db();
        self::assertThrows(
            \RuntimeException::class,
            () ==> $db->escape(
                "I am hiding an invalid \x80 utf-8 continuation byte",
            ),
        );
    }

    public async function testEscapeStringNullByte(): Awaitable<void> {
        $db = await self::db();
        self::assertThrows(
            \RuntimeException::class,
            () ==> $db->escape("I am hiding a \00 byte"),
        );
    }

    public async function testEscapeArray(): Awaitable<void> {
        $db = await self::db();
        self::assertThrows(
            \RuntimeException::class,
            () ==> $db->escape(vec['a', 'b']),
        );
    }

    private static async function db(): Awaitable<Connection> {
        return await SQLiteConnector::open(':memory:');
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_escape_test(
): Awaitable<void> {
    await (new EscapeTest())->run();
}
