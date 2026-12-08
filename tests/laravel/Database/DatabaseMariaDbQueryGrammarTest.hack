namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Grammars\MariaDbGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseMariaDbQueryGrammarTest.php.
 *
 * The grammar escapes bindings itself, so it is built without a
 * connection double.
 *
 * All cases are ported.
 */
final class DatabaseMariaDbQueryGrammarTest extends TestCase {
    public function testToRawSql(): void {
        $query = (new MariaDbGrammar())->substituteBindingsIntoRawSql(
            'select * from "users" where \'Hello\\\'World?\' IS NOT NULL AND "email" = ?',
            vec['foo'],
        );

        self::assertSame(
            'select * from "users" where \'Hello\\\'World?\' IS NOT NULL AND "email" = \'foo\'',
            $query,
        );
    }

    // Added: MariaDB sets a timeout with SET STATEMENT, in seconds.
    public function testTimeout(): void {
        $grammar = new MariaDbGrammar();
        self::assertSame(
            'SET STATEMENT max_statement_time=60 FOR SELECT * FROM `users`',
            $grammar->compileSelect(shape(
                'columns' => Sql::raw('*'),
                'distinct' => false,
                'from' => $grammar->compileFrom('users'),
                'timeout' => 60,
            ))
                ->text(),
        );
    }
}

<<__EntryPoint>>
async function database_mariadb_query_grammar_test(): Awaitable<void> {
    await (new DatabaseMariaDbQueryGrammarTest())->run();
}
