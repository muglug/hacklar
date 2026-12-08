namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Grammars\SQLiteGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseQueryGrammarTest.php.
 *
 * compileOrders() is public and takes the order terms as checked
 * \Hacklar\Sql fragments, which raw expressions are, so it is called
 * directly instead of through reflection. Its result keeps the leading
 * space the grammar joins clauses with, so the test trims it.
 *
 * Left out: testWhereRawReturnsStringWhenExpressionPassed and
 * testWhereRawReturnsStringWhenStringPassed, as the typed builder builds
 * each where clause as a fragment and the grammar has no array-driven
 * whereRaw() compiler.
 */
final class DatabaseQueryGrammarTest extends TestCase {
    public function testCompileOrdersAcceptsExpression(): void {
        $sql = (new SQLiteGrammar())->compileOrders(
            vec[Sql::raw('length("name") desc')],
        );
        self::assertSame(
            'order by length("name") desc',
            Str\lowercase(Str\trim($sql->text())),
        );
    }

    public function testCompileOrdersAcceptsExpressionWithPlaceholders(): void {
        $sql = (new SQLiteGrammar())->compileOrders(
            vec[Sql::raw('field(status, ?, ?) asc')],
        );
        self::assertSame(
            'order by field(status, ?, ?) asc',
            Str\lowercase(Str\trim($sql->text())),
        );
    }
}

<<__EntryPoint>>
async function database_query_grammar_test(): Awaitable<void> {
    await (new DatabaseQueryGrammarTest())->run();
}
