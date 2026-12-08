namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Grammars\SQLiteGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseSQLiteQueryGrammarTest.php.
 *
 * The grammar escapes bindings itself, so it is built without a
 * connection.
 *
 * All cases are ported.
 */
final class DatabaseSQLiteQueryGrammarTest extends TestCase {
    public function testToRawSql(): void {
        $query = (new SQLiteGrammar())->substituteBindingsIntoRawSql(
            'select * from "users" where \'Hello\'\'World?\' IS NOT NULL AND "email" = ?',
            vec['foo'],
        );

        self::assertSame(
            'select * from "users" where \'Hello\'\'World?\' IS NOT NULL AND "email" = \'foo\'',
            $query,
        );
    }

    // Added: the transaction mode picks the BEGIN statement.
    public function testBeginTransactionUsesTheTransactionMode(): void {
        self::assertSame(
            'BEGIN IMMEDIATE TRANSACTION',
            (new SQLiteGrammar('immediate'))->compileBeginTransaction()->text(),
        );
    }
}

<<__EntryPoint>>
async function database_sqlite_query_grammar_test(): Awaitable<void> {
    await (new DatabaseSQLiteQueryGrammarTest())->run();
}
