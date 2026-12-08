namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Schema\Grammars\MySqlGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseMySqlBuilderTest.php.
 *
 * The connection double that checks the statement becomes the schema
 * grammar's compiled SQL, which MySqlBuilder::createDatabase() and
 * dropDatabaseIfExists() run; the charset and collation come from the
 * grammar's connection config.
 *
 * Left out:
 * - testDeleteWithJoinCompilesOrderByAndLimit (MySQL file): it compiles a
 *   string-column join on a query builder without a connection.
 */
final class DatabaseMySqlBuilderTest extends TestCase {
    public function testCreateDatabase(): void {
        $grammar = new MySqlGrammar(
            shape('charset' => 'utf8mb4', 'collation' => 'utf8mb4_unicode_ci'),
        );

        self::assertSame(
            'create database `my_temporary_database` default character set `utf8mb4` default collate `utf8mb4_unicode_ci`',
            $grammar->compileCreateDatabase('my_temporary_database')->text(),
        );
    }

    public function testDropDatabaseIfExists(): void {
        $grammar = new MySqlGrammar();

        self::assertSame(
            'drop database if exists `my_database_a`',
            $grammar->compileDropDatabaseIfExists('my_database_a')->text(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_mysql_builder_test(): Awaitable<void> {
    await (new DatabaseMySqlBuilderTest())->run();
}
