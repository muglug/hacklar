namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Schema\Grammars\MariaDbGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseMariaDbBuilderTest.php.
 *
 * The connection double that checks the statement becomes the schema
 * grammar's compiled SQL, which MariaDbBuilder::createDatabase() and
 * dropDatabaseIfExists() run; the charset and collation come from the
 * grammar's connection config.
 */
final class DatabaseMariaDbBuilderTest extends TestCase {
    public function testCreateDatabase(): void {
        $grammar = new MariaDbGrammar(
            shape('charset' => 'utf8mb4', 'collation' => 'utf8mb4_unicode_ci'),
        );

        self::assertSame(
            'create database `my_temporary_database` default character set `utf8mb4` default collate `utf8mb4_unicode_ci`',
            $grammar->compileCreateDatabase('my_temporary_database')->text(),
        );
    }

    public function testDropDatabaseIfExists(): void {
        $grammar = new MariaDbGrammar();

        self::assertSame(
            'drop database if exists `my_database_a`',
            $grammar->compileDropDatabaseIfExists('my_database_a')->text(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_mariadb_builder_test(): Awaitable<void> {
    await (new DatabaseMariaDbBuilderTest())->run();
}
