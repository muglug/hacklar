namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{Dialect, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\DatabaseMigrationRepository;
use type Illuminate\Database\Schema\{Blueprint, Builder, SchemaColumn};
use type Illuminate\Database\Schema\Grammars\Grammar;

/**
 * Port of laravel/framework tests/Integration/Database/SchemaBuilderTest.php.
 *
 * Each case runs on a fresh connection: an in-memory SQLite database, or
 * the MySQL suite's database with its tables and views dropped first (the
 * file is registered in both suites). getColumn() returns null where
 * Laravel returns an empty array. migrate:install is the migration
 * repository's createRepository().
 *
 * Hack-forced differences:
 * - Blueprints take the schema grammar, so the MySQL toSql() cases build
 *   with Grammar::for(Dialect::MYSQL) and run on both suites.
 * - SQLite's table rebuild (Laravel's BlueprintState) is not ported, so
 *   changing a column, adding a primary or stored column and adding or
 *   dropping foreign keys of an existing SQLite table throw; those cases
 *   run on MySQL only: testChangeToTinyInteger,
 *   testChangeNullableColumn, testModifyingAutoIncrementColumn,
 *   testModifyingColumnToAutoIncrementColumn and
 *   testAlteringTableWithForeignKeyConstraintsEnabled.
 *
 * Left out:
 * - testModifyColumnWithZeroDefaultOnSqlite,
 *   testAddingStoredColumnOnSqlite, testModifyingStoredColumnOnSqlite,
 *   testAddForeignKeysOnSqlite, testDropForeignKeysOnSqlite and
 *   testAddAndDropPrimaryOnSqlite: SQLite table rebuild (see above).
 * - testGetAndDropTypes, testGettingGeneratedColumns (PostgreSQL) and
 *   testSystemVersionedTables (MariaDB): those drivers are not ported.
 * - testGetFullTextIndexes runs on MySQL only, as upstream.
 * - testAddingMacros: schema builder macros are not ported (no magic).
 */
final class SchemaBuilderTest extends TestCase {
    private static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    private static async function connection(): Awaitable<Connection> {
        if (!self::mysql()) return await \App\connect(null, ':memory:');
        $db = await \App\connect();
        $schema = $db->getSchemaBuilder();
        await $schema->dropAllViews();
        await $schema->dropAllTables();
        return $db;
    }

    private static async function schema(): Awaitable<Builder> {
        return (await self::connection())->getSchemaBuilder();
    }

    private static function column(
        vec<SchemaColumn> $columns,
        string $name,
    ): SchemaColumn {
        return C\findx($columns, $column ==> $column['name'] === $name);
    }

    public async function testDropAllTables(): Awaitable<void> {
        $db = await self::connection();
        $schema = $db->getSchemaBuilder();
        await $schema->create('table', (Blueprint $table) ==> {
            $table->increments('id');
        });
        await $schema->dropAllTables();
        await (new DatabaseMigrationRepository($db))->createRepository();
        await $schema->create('table', (Blueprint $table) ==> {
            $table->increments('id');
        });
        self::assertTrue(await $schema->hasTable('table'));
    }

    public async function testDropAllViews(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (id) as select 1'));
        await $db->getSchemaBuilder()->dropAllViews();
        await $db->statement(Sql::raw('create view foo (id) as select 1'));
        self::assertTrue(await $db->getSchemaBuilder()->hasView('foo'));
    }

    public async function testChangeToTinyInteger(): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->string('test_column');
        });
        await $schema->table('test', (Blueprint $table) ==> {
            $table->tinyInteger('test_column')->change();
        });
        self::assertSame(
            'tinyint',
            await $schema->getColumnType('test', 'test_column'),
        );
    }

    public function testChangeToTextColumn(): void {
        foreach (
            dict[
                'tinytext' => ((Blueprint $t) ==> $t->tinyText('test_column')),
                'text' => ((Blueprint $t) ==> $t->text('test_column')),
                'mediumtext' => (
                    (Blueprint $t) ==> $t->mediumText('test_column')
                ),
                'longtext' => ((Blueprint $t) ==> $t->longText('test_column')),
            ] as $type => $column
        ) {
            self::assertSame(
                vec[
                    'alter table `test` modify `test_column` '.
                    $type.
                    ' not null',
                ],
                self::mysqlChange($column),
            );
        }
    }

    public function testChangeTextColumnToTextColumn(): void {
        foreach (
            dict[
                'tinytext' => ((Blueprint $t) ==> $t->tinyText('test_column')),
                'mediumtext' => (
                    (Blueprint $t) ==> $t->mediumText('test_column')
                ),
                'longtext' => ((Blueprint $t) ==> $t->longText('test_column')),
            ] as $type => $column
        ) {
            self::assertSame(
                vec[
                    'alter table `test` modify `test_column` '.
                    $type.
                    ' not null',
                ],
                self::mysqlChange($column),
            );
        }
    }

    // The statements a MySQL blueprint compiles for changing test_column.
    private static function mysqlChange(
        (function(
            Blueprint,
        ): \Illuminate\Database\Schema\ColumnDefinition) $column,
    ): vec<string> {
        $blueprint = new Blueprint(
            Grammar::for(Dialect::MYSQL),
            'test',
            $table ==> {
                $column($table)->change();
            },
        );
        return Vec\map($blueprint->toSql(), $sql ==> $sql->text());
    }

    public function testModifyNullableColumn(): void {
        $blueprint = new Blueprint(
            Grammar::for(Dialect::MYSQL),
            'test',
            $table ==> {
                $table->text('not_null_column_to_not_null')->change();
                $table->text('not_null_column_to_nullable')
                    ->nullable()
                    ->change();
                $table->text('nullable_column_to_nullable')
                    ->nullable()
                    ->change();
                $table->text('nullable_column_to_not_null')->change();
            },
        );
        self::assertSame(
            vec[
                'alter table `test` modify `not_null_column_to_not_null` text not null',
                'alter table `test` modify `not_null_column_to_nullable` text null',
                'alter table `test` modify `nullable_column_to_nullable` text null',
                'alter table `test` modify `nullable_column_to_not_null` text not null',
            ],
            Vec\map($blueprint->toSql(), $sql ==> $sql->text()),
        );
    }

    public async function testChangeNullableColumn(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->string('not_null_column_to_not_null');
            $table->string('not_null_column_to_nullable');
            $table->string('nullable_column_to_nullable')->nullable();
            $table->string('nullable_column_to_not_null')->nullable();
        });
        $columns = await $schema->getColumns('test');
        self::assertFalse(
            self::column($columns, 'not_null_column_to_not_null')['nullable'],
        );
        self::assertFalse(
            self::column($columns, 'not_null_column_to_nullable')['nullable'],
        );
        self::assertTrue(
            self::column($columns, 'nullable_column_to_nullable')['nullable'],
        );
        self::assertTrue(
            self::column($columns, 'nullable_column_to_not_null')['nullable'],
        );
        if (!self::mysql()) return;

        await $schema->table('test', (Blueprint $table) ==> {
            $table->text('not_null_column_to_not_null')->change();
            $table->text('not_null_column_to_nullable')->nullable()->change();
            $table->text('nullable_column_to_nullable')->nullable()->change();
            $table->text('nullable_column_to_not_null')->change();
        });
        $columns = await $schema->getColumns('test');
        self::assertFalse(
            self::column($columns, 'not_null_column_to_not_null')['nullable'],
        );
        self::assertTrue(
            self::column($columns, 'not_null_column_to_nullable')['nullable'],
        );
        self::assertTrue(
            self::column($columns, 'nullable_column_to_nullable')['nullable'],
        );
        self::assertFalse(
            self::column($columns, 'nullable_column_to_not_null')['nullable'],
        );
    }

    public async function testRenameColumnWithDefault(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->timestamp('foo')->useCurrent();
            $table->string('bar')->default('value');
        });
        $columns = await $schema->getColumns('test');
        $defaultFoo = self::column($columns, 'foo')['default'];
        $defaultBar = self::column($columns, 'bar')['default'];

        await $schema->table('test', (Blueprint $table) ==> {
            $table->renameColumn('foo', 'new_foo');
            $table->renameColumn('bar', 'new_bar');
        });

        $columns = await $schema->getColumns('test');
        self::assertEquals(
            $defaultFoo,
            self::column($columns, 'new_foo')['default'],
        );
        self::assertEquals(
            $defaultBar,
            self::column($columns, 'new_bar')['default'],
        );
    }

    public async function testCompoundPrimaryWithAutoIncrement(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->id();
            $table->uuid();
            $table->primary(vec['id', 'uuid']);
        });
        self::assertTrue(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertTrue(
            await $schema->hasIndex('test', vec['id', 'uuid'], 'primary'),
        );
    }

    public async function testModifyingAutoIncrementColumn(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->increments('id');
        });
        self::assertTrue(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertTrue(await $schema->hasIndex('test', vec['id'], 'primary'));
        if (!self::mysql()) return;

        await $schema->table('test', (Blueprint $table) ==> {
            $table->bigIncrements('id')->change();
        });
        self::assertTrue(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertTrue(await $schema->hasIndex('test', vec['id'], 'primary'));
    }

    public async function testModifyingColumnToAutoIncrementColumn(
    ): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->unsignedBigInteger('id');
        });
        self::assertFalse(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertFalse(
            await $schema->hasIndex('test', vec['id'], 'primary'),
        );
        if (!self::mysql()) return;

        await $schema->table('test', (Blueprint $table) ==> {
            $table->bigIncrements('id')->primary()->change();
        });
        self::assertTrue(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertTrue(await $schema->hasIndex('test', vec['id'], 'primary'));
    }

    public async function testAddingAutoIncrementColumn(): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->string('name');
        });
        await $schema->table('test', (Blueprint $table) ==> {
            $table->bigIncrements('id');
        });
        self::assertTrue(
            self::column(
                await $schema->getColumns('test'),
                'id',
            )['auto_increment'],
        );
        self::assertTrue(await $schema->hasIndex('test', vec['id'], 'primary'));
    }

    public async function testGetTables(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->comment('This is a comment');
            $table->increments('id');
        });
        await $schema->create('bar', (Blueprint $table) ==> {
            $table->string('name');
        });
        await $schema->create('baz', (Blueprint $table) ==> {
            $table->integer('votes');
        });
        $tables = await $schema->getTables();
        $names = Vec\map($tables, $table ==> $table['name']);
        foreach (vec['foo', 'bar', 'baz'] as $name)
            self::assertTrue(C\contains($names, $name));
        if (self::mysql()) {
            self::assertTrue(C\any(
                $tables,
                $table ==> $table['name'] === 'foo' &&
                    $table['comment'] === 'This is a comment',
            ));
        }
    }

    public async function testHasView(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (id) as select 1'));
        self::assertTrue(await $db->getSchemaBuilder()->hasView('foo'));
    }

    public async function testGetViews(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (id) as select 1'));
        await $db->statement(Sql::raw('create view bar (name) as select 1'));
        await $db->statement(Sql::raw('create view baz (votes) as select 1'));
        $names = Vec\map(
            await $db->getSchemaBuilder()->getViews(),
            $view ==> $view['name'],
        );
        foreach (vec['foo', 'bar', 'baz'] as $name)
            self::assertTrue(C\contains($names, $name));
    }

    public async function testGetColumns(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->id();
            $table->string('bar')->nullable();
            $table->string('baz')->default('test');
        });
        $columns = await $schema->getColumns('foo');
        self::assertCount(3, $columns);
        self::assertTrue(C\any(
            $columns,
            $c ==>
                $c['name'] === 'id' && $c['auto_increment'] && !$c['nullable'],
        ));
        self::assertTrue(
            C\any($columns, $c ==> $c['name'] === 'bar' && $c['nullable']),
        );
        self::assertTrue(C\any(
            $columns,
            $c ==> $c['name'] === 'baz' &&
                !$c['nullable'] &&
                Str\contains($c['default'] ?? '', 'test'),
        ));
    }

    public async function testGetColumnsWithUnknownTable(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->id();
            $table->string('bar')->nullable();
        });
        self::assertEmpty(await $schema->getColumns('baz'));
    }

    public async function testGetColumn(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->id();
            $table->string('bar')->nullable();
            $table->string('baz')->default('test');
        });
        $column = await $schema->getColumn('foo', 'bar');
        self::assertSame('bar', $column['name'] ?? null);
        self::assertTrue($column['nullable'] ?? false);
    }

    public async function testGetColumnIsCaseInsensitive(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->string('bar');
        });
        self::assertSame(
            'bar',
            (await $schema->getColumn('foo', 'BAR'))['name'] ?? null,
        );
    }

    public async function testGetColumnWithUnknownColumn(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->id();
            $table->string('bar')->nullable();
        });
        self::assertNull(await $schema->getColumn('foo', 'baz'));
    }

    public async function testGetColumnsOnView(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (bar) as select 1'));
        $columns = await $db->getSchemaBuilder()->getColumns('foo');
        self::assertCount(1, $columns);
        self::assertSame('bar', $columns[0]['name']);
    }

    public async function testGetColumnOnView(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (bar) as select 1'));
        self::assertSame(
            'bar',
            (await $db->getSchemaBuilder()->getColumn('foo', 'bar'))['name'] ??
                null,
        );
    }

    public async function testGetColumnOnViewWithUnknonwColumn(
    ): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw('create view foo (bar) as select 1'));
        self::assertNull(await $db->getSchemaBuilder()
            ->getColumn('foo', 'baz'));
    }

    public async function testGetIndexes(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->string('bar')->index('my_index');
        });
        $indexes = await $schema->getIndexes('foo');
        self::assertCount(1, $indexes);
        self::assertSame('my_index', $indexes[0]['name']);
        self::assertSame(vec['bar'], $indexes[0]['columns']);
        self::assertFalse($indexes[0]['unique']);
        self::assertFalse($indexes[0]['primary']);
        self::assertTrue(await $schema->hasIndex('foo', 'my_index'));
        self::assertTrue(await $schema->hasIndex('foo', vec['bar']));
        self::assertFalse(
            await $schema->hasIndex('foo', 'my_index', 'primary'),
        );
        self::assertFalse(await $schema->hasIndex('foo', vec['bar'], 'unique'));
    }

    public async function testHasIndexNameIsCaseInsensitive(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->string('bar')->index('IDX_MyIndex');
        });
        self::assertTrue(await $schema->hasIndex('foo', 'IDX_MyIndex'));
        self::assertTrue(await $schema->hasIndex('foo', 'idx_myindex'));
        self::assertSame('idx_myindex', (
            await $schema->getIndexes('foo')
        )[0]['name']);
    }

    public async function testGetUniqueIndexes(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->id();
            $table->string('bar');
            $table->integer('baz');
            $table->unique(vec['baz', 'bar']);
        });
        $indexes = await $schema->getIndexes('foo');
        self::assertCount(2, $indexes);
        self::assertTrue(C\any(
            $indexes,
            $i ==> $i['columns'] === vec['id'] && $i['primary'],
        ));
        self::assertTrue(C\any(
            $indexes,
            $i ==> $i['name'] === 'foo_baz_bar_unique' &&
                $i['columns'] === vec['baz', 'bar'] &&
                $i['unique'],
        ));
        self::assertTrue(await $schema->hasIndex('foo', 'foo_baz_bar_unique'));
        self::assertTrue(
            await $schema->hasIndex('foo', 'foo_baz_bar_unique', 'unique'),
        );
        self::assertTrue(await $schema->hasIndex('foo', vec['baz', 'bar']));
        self::assertTrue(
            await $schema->hasIndex('foo', vec['baz', 'bar'], 'unique'),
        );
        self::assertFalse(
            await $schema->hasIndex('foo', vec['baz', 'bar'], 'primary'),
        );
    }

    public async function testGetIndexesWithCompositeKeys(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->unsignedBigInteger('key');
            $table->string('bar')->unique();
            $table->integer('baz');
            $table->primary(vec['baz', 'key']);
        });
        $indexes = await $schema->getIndexes('foo');
        self::assertCount(2, $indexes);
        self::assertTrue(C\any(
            $indexes,
            $i ==> $i['columns'] === vec['baz', 'key'] && $i['primary'],
        ));
        self::assertTrue(C\any(
            $indexes,
            $i ==> $i['name'] === 'foo_bar_unique' &&
                $i['columns'] === vec['bar'] &&
                $i['unique'],
        ));
    }

    public async function testGetFullTextIndexes(): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('articles', (Blueprint $table) ==> {
            $table->id();
            $table->string('title', 200);
            $table->text('body');
            $table->fullText(vec['body', 'title']);
        });
        $indexes = await $schema->getIndexes('articles');
        self::assertCount(2, $indexes);
        self::assertTrue(C\any(
            $indexes,
            $i ==> $i['columns'] === vec['id'] && $i['primary'],
        ));
        self::assertTrue(
            C\any(
                $indexes,
                $i ==> $i['name'] === 'articles_body_title_fulltext',
            ),
        );
    }

    public async function testHasIndexOrder(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('foo', (Blueprint $table) ==> {
            $table->integer('bar');
            $table->integer('baz');
            $table->integer('qux');
            $table->unique(vec['bar', 'baz']);
            $table->index(vec['baz', 'bar']);
            $table->index(vec['baz', 'qux']);
        });
        self::assertTrue(await $schema->hasIndex('foo', vec['bar', 'baz']));
        self::assertTrue(
            await $schema->hasIndex('foo', vec['bar', 'baz'], 'unique'),
        );
        self::assertTrue(await $schema->hasIndex('foo', vec['baz', 'bar']));
        self::assertFalse(
            await $schema->hasIndex('foo', vec['baz', 'bar'], 'unique'),
        );
        self::assertTrue(await $schema->hasIndex('foo', vec['baz', 'qux']));
        self::assertFalse(await $schema->hasIndex('foo', vec['qux', 'baz']));
    }

    public async function testGetForeignKeys(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('users', (Blueprint $table) ==> {
            $table->id();
        });
        await $schema->create('posts', (Blueprint $table) ==> {
            $table->foreignId('user_id')
                ->nullable()
                ->constrained()
                ->cascadeOnUpdate()
                ->nullOnDelete();
        });
        $foreignKeys = await $schema->getForeignKeys('posts');
        self::assertCount(1, $foreignKeys);
        self::assertTrue(C\any(
            $foreignKeys,
            $f ==> $f['columns'] === vec['user_id'] &&
                $f['foreign_table'] === 'users' &&
                $f['foreign_columns'] === vec['id'] &&
                $f['on_update'] === 'cascade' &&
                $f['on_delete'] === 'set null',
        ));
    }

    public async function testGetCompoundForeignKeys(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('parent', (Blueprint $table) ==> {
            $table->id();
            $table->integer('a');
            $table->integer('b');
            $table->unique(vec['b', 'a']);
        });
        await $schema->create('child', (Blueprint $table) ==> {
            $table->integer('c');
            $table->integer('d');
            $table->foreign(vec['d', 'c'], 'test_fk')
                ->references(vec['b', 'a'])
                ->on('parent');
        });
        $foreignKeys = await $schema->getForeignKeys('child');
        self::assertCount(1, $foreignKeys);
        self::assertTrue(C\any(
            $foreignKeys,
            $f ==> $f['columns'] === vec['d', 'c'] &&
                $f['foreign_table'] === 'parent' &&
                $f['foreign_columns'] === vec['b', 'a'],
        ));
    }

    public async function testAlteringTableWithForeignKeyConstraintsEnabled(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $db = await self::connection();
        $schema = $db->getSchemaBuilder();
        await $schema->enableForeignKeyConstraints();
        await $schema->create('parents', (Blueprint $table) ==> {
            $table->id();
            $table->text('name');
        });
        await $schema->create('children', (Blueprint $table) ==> {
            $table->foreignId('parent_id')->constrained();
        });
        await $db->statement(
            Sql::raw('insert into parents (name) values (')
                ->then(Sql::value('foo'))
                ->then(Sql::raw(')')),
        );
        await $db->statement(
            Sql::raw('insert into children (parent_id) select id from parents'),
        );
        await $schema->table('parents', (Blueprint $table) ==> {
            $table->string('name')->change();
        });
        $foreignKeys = await $schema->getForeignKeys('children');
        self::assertCount(1, $foreignKeys);
        self::assertTrue(C\any(
            $foreignKeys,
            $f ==> $f['columns'] === vec['parent_id'] &&
                $f['foreign_table'] === 'parents' &&
                $f['foreign_columns'] === vec['id'],
        ));
    }
}

<<__EntryPoint>>
async function laravel_integration_database_schema_builder_test(
): Awaitable<void> {
    await (new SchemaBuilderTest())->run();
}
