namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Schema\Grammars\SQLiteGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseAbstractSchemaGrammarTest.php.
 *
 * Hack-forced differences:
 * - Hack has no anonymous classes, and the abstract grammar declares every
 *   compile method, so the base compileCreateDatabase() and
 *   compileDropDatabaseIfExists() are reached through SQLiteGrammar, which
 *   inherits both.
 * - Identifiers are quoted with backticks, which SQLite and MySQL both
 *   accept, where Laravel's base grammar writes double quotes.
 */
final class DatabaseAbstractSchemaGrammarTest extends TestCase {
    public function testCreateDatabase(): void {
        $grammar = new SQLiteGrammar();

        self::assertSame(
            'create database `foo`',
            $grammar->compileCreateDatabase('foo')->text(),
        );
    }

    public function testDropDatabaseIfExists(): void {
        $grammar = new SQLiteGrammar();

        self::assertSame(
            'drop database if exists `foo`',
            $grammar->compileDropDatabaseIfExists('foo')->text(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_abstract_schema_grammar_test(
): Awaitable<void> {
    await (new DatabaseAbstractSchemaGrammarTest())->run();
}
