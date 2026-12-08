namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Grammars\{Grammar, MySqlGrammar};

/**
 * Port of laravel/framework tests/Database/DatabaseMySqlQueryGrammarTest.php.
 *
 * The grammar escapes bindings itself, so it is built without a
 * connection double. The timeout cases compile a select from its parts
 * with compileSelect(), as the typed builder does, instead of building it
 * with a string-column builder; the fragments quote identifiers as
 * Laravel does.
 *
 * Left out: testTimeoutThrowsExceptionForNegativeValue, which checks the
 * builder's timeout() rather than the grammar; tests/query_builder.hack
 * covers it.
 */
final class DatabaseMySqlQueryGrammarTest extends TestCase {
    private static function select(
        Grammar $grammar,
        Sql $columns,
        ?int $timeout,
        bool $distinct = false,
        ?Sql $where = null,
    ): string {
        $from = $grammar->compileFrom('users');
        if ($where is nonnull)
            $from = $from->then($grammar->compileWheres($where));
        return $grammar->compileSelect(shape(
            'columns' => $columns,
            'distinct' => $distinct,
            'from' => $from,
            'timeout' => $timeout,
        ))
            ->text();
    }

    public function testToRawSql(): void {
        $query = (new MySqlGrammar())->substituteBindingsIntoRawSql(
            'select * from "users" where \'Hello\\\'World?\' IS NOT NULL AND "email" = ?',
            vec['foo'],
        );

        self::assertSame(
            'select * from "users" where \'Hello\\\'World?\' IS NOT NULL AND "email" = \'foo\'',
            $query,
        );
    }

    public function testTimeout(): void {
        self::assertSame(
            'SELECT /*+ MAX_EXECUTION_TIME(60000) */ * FROM `users` WHERE `email` LIKE ?',
            self::select(
                new MySqlGrammar(),
                Sql::raw('*'),
                60,
                false,
                Sql::identifier('email')->then(Sql::raw(' LIKE '))
                    ->then(Sql::value('%test%')),
            ),
        );
    }

    public function testTimeoutWithDistinct(): void {
        self::assertSame(
            'SELECT /*+ MAX_EXECUTION_TIME(30000) */ DISTINCT * FROM `users`',
            self::select(new MySqlGrammar(), Sql::raw('*'), 30, true),
        );
    }

    public function testTimeoutWithAggregate(): void {
        self::assertSame(
            'SELECT /*+ MAX_EXECUTION_TIME(10000) */ count(*) AS `aggregate` FROM `users`',
            self::select(
                new MySqlGrammar(),
                Sql::raw('count(*) AS ')->then(Sql::identifier('aggregate')),
                10,
            ),
        );
    }

    public function testTimeoutNullRemovesTimeout(): void {
        self::assertSame(
            'SELECT * FROM `users`',
            self::select(new MySqlGrammar(), Sql::raw('*'), null),
        );
    }
}

<<__EntryPoint>>
async function database_mysql_query_grammar_test(): Awaitable<void> {
    await (new DatabaseMySqlQueryGrammarTest())->run();
}
