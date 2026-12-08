namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\ConnectionResolver;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Validation\DatabasePresenceVerifier;

/**
 * Port of laravel/framework
 * tests/Validation/ValidationDatabasePresenceVerifierTest.php.
 *
 * Laravel checks the query-builder calls on doubles; the verifier here
 * builds SQL directly (see DatabasePresenceVerifier), so each case runs
 * the count against an in-memory SQLite table and checks the result.
 * Left out: testBasicCountWithClosures, as Closure conditions over the
 * query builder are not ported. The extra conditions are strings, so the
 * boolean condition (faz => true) is the string '1'.
 */
final class ValidationDatabasePresenceVerifierTest extends TestCase {
    private async function verifier(): Awaitable<DatabasePresenceVerifier> {
        $conn = await SQLiteConnector::connect(':memory:');
        await $conn->statement(Sql::raw(
            'CREATE TABLE "table" (id INTEGER PRIMARY KEY, "column" TEXT, foo TEXT, bar TEXT, baz TEXT, faz TEXT, "not" TEXT)',
        ));
        // Rows 1-3 match every extra condition; rows 4-7 each fail one.
        await $conn->statement(Sql::raw(
            "INSERT INTO \"table\" VALUES (1, 'value', NULL, 'x', 'taylor', '1', 'user'), (2, 'value', NULL, 'x', 'taylor', '1', 'user'), (3, 'value', NULL, 'x', 'taylor', '1', 'guest'), (4, 'value', 'x', 'x', 'taylor', '1', 'user'), (5, 'value', NULL, NULL, 'taylor', '1', 'user'), (6, 'value', NULL, 'x', 'otwell', '1', 'user'), (7, 'value', NULL, 'x', 'taylor', '1', 'admin'), (8, 'other', NULL, 'x', 'taylor', '1', 'user'), (9, '0', NULL, 'x', 'taylor', '1', 'user'), (10, '7', NULL, 'x', 'taylor', '1', 'user')",
        ));
        $db = new ConnectionResolver();
        $db->addConnection('connection', $conn);
        $verifier = new DatabasePresenceVerifier($db);
        $verifier->setConnection('connection');
        return $verifier;
    }

    public async function testBasicCount(): Awaitable<void> {
        $verifier = await $this->verifier();
        $extra = dict[
            'foo' => 'NULL',
            'bar' => 'NOT_NULL',
            'baz' => 'taylor',
            'faz' => '1',
            'not' => '!admin',
        ];

        self::assertSame(
            3,
            await $verifier->getCount(
                'table',
                'column',
                'value',
                null,
                null,
                $extra,
            ),
        );
    }

    public async function testGetCountWithValidExcludeId(): Awaitable<void> {
        $verifier = await $this->verifier();

        self::assertSame(
            6,
            await $verifier->getCount('table', 'column', 'value', 3, 'id'),
        );
        // Laravel's "NULL" exclude ID excludes nothing.
        self::assertSame(
            7,
            await $verifier->getCount('table', 'column', 'value', 'NULL', 'id'),
        );
    }

    public async function testIntegersAndBooleansAreComparedAsStrings(
    ): Awaitable<void> {
        $verifier = await $this->verifier();

        self::assertSame(1, await $verifier->getCount('table', 'column', 0));

        self::assertSame(
            3,
            await $verifier->getMultiCount(
                'table',
                'column',
                vec[false, true, 7, 'value'],
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_validation_database_presence_verifier_test(
): Awaitable<void> {
    await (new ValidationDatabasePresenceVerifierTest())->run();
}
