namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\{Blueprint, SQLiteBuilder};
use type Illuminate\Database\Schema\Grammars\{GrammarConfig, SQLiteGrammar};

/**
 * Port of laravel/framework
 * tests/Database/DatabaseSchemaBuilderIntegrationTest.php.
 *
 * Each test opens its own in-memory SQLite connection instead of a Capsule
 * manager. The table prefix and prefix_indexes live on the schema grammar,
 * so prefixed tests build the SQLiteBuilder with a configured grammar.
 *
 * Left out:
 * - testHasForeignKeyCanMatchForeignKeyNamesAndColumns: it subclasses
 *   Builder to stub getForeignKeys; Builder is sealed.
 */
final class DatabaseSchemaBuilderIntegrationTest extends TestCase {
    private static async function schemaBuilder(
        GrammarConfig $config = shape(),
    ): Awaitable<SQLiteBuilder> {
        $connection = await SQLiteConnector::connect(':memory:');
        return new SQLiteBuilder($connection, new SQLiteGrammar($config));
    }

    public async function testHasColumnWithTablePrefix(): Awaitable<void> {
        $schema = await self::schemaBuilder(shape('prefix' => 'test_'));
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name');
        });

        self::assertTrue(await $schema->hasColumn('table1', 'name'));
        self::assertTrue(await $schema->hasTable('table1'));
        self::assertSame(
            vec['test_table1'],
            await $schema->getTableListing(null, false),
        );
    }

    public async function testHasColumnAndIndexWithPrefixIndexDisabled(
    ): Awaitable<void> {
        $schema = await self::schemaBuilder(
            shape('prefix' => 'example_', 'prefix_indexes' => false),
        );
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name')->index();
        });

        self::assertTrue(
            await $schema->hasIndex('table1', 'table1_name_index'),
        );
    }

    public async function testHasColumnAndIndexWithPrefixIndexEnabled(
    ): Awaitable<void> {
        $schema = await self::schemaBuilder(
            shape('prefix' => 'example_', 'prefix_indexes' => true),
        );
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name')->index();
        });

        self::assertTrue(
            await $schema->hasIndex('table1', 'example_table1_name_index'),
        );
    }

    public async function testHasForeignKeyWithSQLiteForeignKeys(
    ): Awaitable<void> {
        $schema = await self::schemaBuilder();
        await $schema->create('users', (Blueprint $table) ==> {
            $table->id();
        });
        await $schema->create('posts', (Blueprint $table) ==> {
            $table->id();
            $table->foreignId('user_id');
            $table->foreign('user_id', 'posts_user_id_foreign')
                ->references('id')
                ->on('users');
        });

        self::assertTrue(await $schema->hasForeignKey('posts', vec['user_id']));
        self::assertFalse(
            await $schema->hasForeignKey('posts', vec['missing_id']),
        );
    }

    public async function testDropColumnWithTablePrefix(): Awaitable<void> {
        $schema = await self::schemaBuilder(shape('prefix' => 'test_'));
        await $schema->create('pandemic_table', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('stay_home');
            $table->string('covid19');
            $table->string('wear_mask');
        });

        // drop single columns
        self::assertTrue(
            await $schema->hasColumn('pandemic_table', 'stay_home'),
        );
        await $schema->dropColumns('pandemic_table', 'stay_home');
        self::assertFalse(
            await $schema->hasColumn('pandemic_table', 'stay_home'),
        );

        // drop multiple columns
        self::assertTrue(await $schema->hasColumn('pandemic_table', 'covid19'));
        await $schema->dropColumns(
            'pandemic_table',
            vec['covid19', 'wear_mask'],
        );
        self::assertFalse(
            await $schema->hasColumn('pandemic_table', 'wear_mask'),
        );
        self::assertFalse(
            await $schema->hasColumn('pandemic_table', 'covid19'),
        );
    }
}

<<__EntryPoint>>
async function database_schema_builder_integration_test(): Awaitable<void> {
    await (new DatabaseSchemaBuilderIntegrationTest())->run();
}
