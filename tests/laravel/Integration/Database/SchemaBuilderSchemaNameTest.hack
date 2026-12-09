namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\{Blueprint, Builder};

/**
 * Port of laravel/framework tests/Integration/Database/SchemaBuilderSchemaNameTest.php.
 *
 * The cases run once per connection of upstream's connectionProvider: one
 * without a table prefix and one with the "example_" prefix and
 * prefix_indexes. This abstract base holds the cases; a driver's subclass
 * opens the connections with the my_schema schema attached and runs them.
 * Upstream runs the base on the default connection and skips it on an
 * in-memory SQLite database; here the SQLite subclass in
 * Sqlite/SchemaBuilderSchemaNameTest.hack is the one that runs.
 *
 * getTableListing() and getViews() take one schema, so the listings over
 * both schemas are merged. Upstream's migrations table is not created.
 *
 * Left out:
 * - testModifyColumns, and the renameIndex() steps of testIndexes and the
 *   dropForeign() step of testForeignKeysOnSameSchema, and dropPrimary()
 *   in testIndexes (the primary key's indexes stay listed): on SQLite these
 *   rebuild the table from the live schema, which the SQLite schema
 *   grammar does not support yet.
 * - testForeignKeys, testComment, testAutoIncrementStartingValue,
 *   testHasTable: MySQL, MariaDB, PostgreSQL or SQL Server only; creating
 *   the my_schema database needs a server user allowed to create
 *   databases, which the MySQL test user is not.
 */
abstract class SchemaBuilderSchemaNameTest extends TestCase {
    abstract protected function connection(
        bool $prefixed,
    ): Awaitable<Connection>;

    // Upstream's connectionProvider: each case runs on both connections.
    private async function eachConnection(
        (function(Connection, Builder, bool): Awaitable<void>) $case,
    ): Awaitable<void> {
        foreach (vec[false, true] as $prefixed) {
            $db = await $this->connection($prefixed);
            await $case($db, $db->getSchemaBuilder(), $prefixed);
        }
    }

    private static async function listing(
        Builder $schema,
    ): Awaitable<vec<string>> {
        $current = await $schema->getCurrentSchemaName() ?? 'main';
        return Vec\sort(Vec\concat(
            await $schema->getTableListing($current),
            await $schema->getTableListing('my_schema'),
        ));
    }

    private static async function columnDefault(
        Builder $schema,
        string $table,
        string $column,
    ): Awaitable<string> {
        $found = C\find(
            await $schema->getColumns($table),
            $c ==> $c['name'] === $column,
        );
        return $found['default'] ?? '';
    }

    public async function testSchemas(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            $schemas = await $schema->getSchemas();
            self::assertSame(
                await $schema->getCurrentSchemaName(),
                C\find($schemas, $s ==> $s['default'])['name'] ?? null,
            );
            self::assertEquals(
                vec['main', 'my_schema'],
                Vec\sort(Vec\map($schemas, $s ==> $s['name'])),
            );
        });
    }

    public async function testCreate(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
            });

            self::assertTrue(await $schema->hasTable('my_schema.table'));
            self::assertFalse(await $schema->hasTable('table'));
            $tableName = $prefixed ? 'example_table' : 'table';
            self::assertEquals(
                vec['my_schema.'.$tableName],
                await self::listing($schema),
            );
        });
    }

    public async function testRename(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
            });
            await $schema->create('table', (Blueprint $table) ==> {
                $table->id();
            });
            self::assertTrue(await $schema->hasTable('my_schema.table'));
            self::assertFalse(await $schema->hasTable('my_schema.new_table'));
            self::assertTrue(await $schema->hasTable('table'));
            self::assertFalse(await $schema->hasTable('my_table'));

            await $schema->rename('my_schema.table', 'new_table');
            await $schema->rename('table', 'my_table');

            self::assertTrue(await $schema->hasTable('my_schema.new_table'));
            self::assertFalse(await $schema->hasTable('my_schema.table'));
            self::assertTrue(await $schema->hasTable('my_table'));
            self::assertFalse(await $schema->hasTable('table'));
        });
    }

    public async function testDrop(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
            });
            await $schema->create('table', (Blueprint $table) ==> {
                $table->id();
            });
            $current = await $schema->getCurrentSchemaName() ?? 'main';
            $tableName = $prefixed ? 'example_table' : 'table';
            self::assertEquals(
                Vec\sort(vec[$current.'.'.$tableName, 'my_schema.'.$tableName]),
                await self::listing($schema),
            );

            await $schema->drop('my_schema.table');

            self::assertFalse(await $schema->hasTable('my_schema.table'));
            self::assertTrue(await $schema->hasTable('table'));
            self::assertEquals(
                vec[$current.'.'.$tableName],
                await self::listing($schema),
            );
        });
    }

    public async function testDropIfExists(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
            });
            await $schema->create('table', (Blueprint $table) ==> {
                $table->id();
            });

            await $schema->dropIfExists('my_schema.table');
            await $schema->dropIfExists('my_schema.fake_table');

            self::assertFalse(await $schema->hasTable('my_schema.table'));
            self::assertTrue(await $schema->hasTable('table'));
        });
    }

    public async function testAddColumns(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
                $table->string('title')->default('default schema title');
            });
            await $schema->create('my_table', (Blueprint $table) ==> {
                $table->id();
                $table->string('name')->default('default name');
            });
            self::assertEquals(
                vec['id', 'title'],
                await $schema->getColumnListing('my_schema.table'),
            );
            self::assertEquals(
                vec['id', 'name'],
                await $schema->getColumnListing('my_table'),
            );

            await $schema->table('my_schema.table', (Blueprint $table) ==> {
                $table->string('name')->default('default schema name');
                $table->integer('count')->default(0);
            });
            await $schema->table('my_table', (Blueprint $table) ==> {
                $table->integer('count')->default(0);
                $table->string('title')->default('default title');
            });

            self::assertEquals(
                vec['id', 'title', 'name', 'count'],
                await $schema->getColumnListing('my_schema.table'),
            );
            self::assertEquals(
                vec['id', 'name', 'count', 'title'],
                await $schema->getColumnListing('my_table'),
            );
            self::assertStringContainsString(
                'default schema name',
                await self::columnDefault($schema, 'my_schema.table', 'name'),
            );
            self::assertStringContainsString(
                'default schema name',
                (
                    await $schema->getColumn('my_schema.table', 'name')
                )['default'] ??
                    '',
            );
            self::assertStringContainsString(
                'default schema title',
                await self::columnDefault($schema, 'my_schema.table', 'title'),
            );
            self::assertStringContainsString(
                'default name',
                await self::columnDefault($schema, 'my_table', 'name'),
            );
            self::assertStringContainsString(
                'default title',
                (await $schema->getColumn('my_table', 'title'))['default'] ??
                    '',
            );
        });
    }

    public async function testRenameColumns(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
                $table->string('title')->default('default schema title');
            });
            await $schema->create('table', (Blueprint $table) ==> {
                $table->id();
                $table->string('name')->default('default name');
            });
            self::assertTrue(
                await $schema->hasColumn('my_schema.table', 'title'),
            );
            self::assertTrue(await $schema->hasColumn('table', 'name'));

            await $schema->table('my_schema.table', (Blueprint $table) ==> {
                $table->renameColumn('title', 'new_title');
            });
            await $schema->table('table', (Blueprint $table) ==> {
                $table->renameColumn('name', 'new_name');
            });

            self::assertFalse(
                await $schema->hasColumn('my_schema.table', 'title'),
            );
            self::assertTrue(
                await $schema->hasColumn('my_schema.table', 'new_title'),
            );
            self::assertFalse(await $schema->hasColumn('table', 'name'));
            self::assertTrue(await $schema->hasColumn('table', 'new_name'));
            self::assertStringContainsString(
                'default schema title',
                await self::columnDefault(
                    $schema,
                    'my_schema.table',
                    'new_title',
                ),
            );
            self::assertStringContainsString(
                'default name',
                await self::columnDefault($schema, 'table', 'new_name'),
            );
        });
    }

    public async function testDropColumns(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $_prefixed) ==> {
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
                $table->string('name')->default('default schema name');
                $table->integer('count')->default(20);
                $table->string('title')->default('default schema title');
            });
            await $schema->create('table', (Blueprint $table) ==> {
                $table->id();
                $table->string('name')->default('default name');
                $table->integer('count')->default(10);
                $table->string('title')->default('default title');
            });
            self::assertTrue(await $schema->hasColumns(
                'my_schema.table',
                vec['id', 'name', 'count', 'title'],
            ));
            self::assertTrue(
                await $schema->hasColumns(
                    'table',
                    vec['id', 'name', 'count', 'title'],
                ),
            );

            await $schema->dropColumns('my_schema.table', vec['name', 'count']);
            await $schema->dropColumns('table', vec['name', 'title']);

            self::assertTrue(
                await $schema->hasColumns(
                    'my_schema.table',
                    vec['id', 'title'],
                ),
            );
            self::assertFalse(
                await $schema->hasColumn('my_schema.table', 'name'),
            );
            self::assertFalse(
                await $schema->hasColumn('my_schema.table', 'count'),
            );
            self::assertTrue(
                await $schema->hasColumns('table', vec['id', 'count']),
            );
            self::assertFalse(await $schema->hasColumn('table', 'name'));
            self::assertFalse(await $schema->hasColumn('table', 'title'));
            self::assertStringContainsString(
                'default schema title',
                await self::columnDefault($schema, 'my_schema.table', 'title'),
            );
            self::assertStringContainsString(
                '10',
                await self::columnDefault($schema, 'table', 'count'),
            );
        });
    }

    public async function testIndexes(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $prefixed) ==> {
            foreach (vec['my_schema.table', 'my_table'] as $name) {
                await $schema->create($name, (Blueprint $table) ==> {
                    $table->string('code')->primary();
                    $table->string('email')->unique();
                    $table->integer('name')->index();
                    $table->integer('title')->index();
                });
                self::assertTrue(
                    await $schema->hasIndex($name, vec['code'], 'primary'),
                );
                self::assertTrue(
                    await $schema->hasIndex($name, vec['email'], 'unique'),
                );
                self::assertTrue(await $schema->hasIndex($name, vec['name']));
            }
            $schemaIndexName = $prefixed
                ? 'my_schema_example_table_title_index'
                : 'my_schema_table_title_index';
            $indexName = $prefixed
                ? 'example_my_table_title_index'
                : 'my_table_title_index';
            self::assertTrue(
                await $schema->hasIndex('my_schema.table', $schemaIndexName),
            );
            self::assertTrue(await $schema->hasIndex('my_table', $indexName));

            foreach (
                dict[
                    'my_schema.table' => $schemaIndexName,
                    'my_table' => $indexName,
                ] as $name => $titleIndex
            ) {
                await $schema->table($name, (Blueprint $table) ==> {
                    $table->dropUnique(vec['email']);
                    $table->dropIndex(vec['name']);
                    $table->dropIndex($titleIndex);
                });
            }

            foreach (vec['my_schema.table', 'my_table'] as $name) {
                self::assertEmpty(Vec\filter(
                    await $schema->getIndexListing($name),
                    $index ==> $index !== 'primary' &&
                        !Str\starts_with($index, 'sqlite_autoindex_'),
                ));
            }
        });
    }

    public async function testForeignKeysOnSameSchema(): Awaitable<void> {
        await $this->eachConnection(async ($_db, $schema, $prefixed) ==> {
            await $schema->create(
                'my_schema.my_tables',
                (Blueprint $table) ==> {
                    $table->id();
                },
            );
            await $schema->create('my_schema.table', (Blueprint $table) ==> {
                $table->id();
                $table->foreignId('my_table_id')->constrained();
            });
            await $schema->create(
                'my_schema.second_table',
                (Blueprint $table) ==> {
                    $table->unsignedBigInteger('table_id');
                    $table->foreign('table_id')->references('id')->on('table');
                },
            );
            $myTableName = $prefixed ? 'example_my_tables' : 'my_tables';
            $tableName = $prefixed ? 'example_table' : 'table';

            self::assertTrue(C\any(
                await $schema->getForeignKeys('my_schema.table'),
                $foreign ==> $foreign['columns'] === vec['my_table_id'] &&
                    $foreign['foreign_table'] === $myTableName &&
                    $foreign['foreign_schema'] === 'my_schema' &&
                    $foreign['foreign_columns'] === vec['id'],
            ));
            self::assertTrue(C\any(
                await $schema->getForeignKeys('my_schema.second_table'),
                $foreign ==> $foreign['columns'] === vec['table_id'] &&
                    $foreign['foreign_table'] === $tableName &&
                    $foreign['foreign_schema'] === 'my_schema' &&
                    $foreign['foreign_columns'] === vec['id'],
            ));
        });
    }

    public async function testHasView(): Awaitable<void> {
        await $this->eachConnection(async ($db, $schema, $prefixed) ==> {
            $grammar = $db->getSchemaGrammar();
            await $db->statement(
                Sql::raw('create view ')
                    ->then($grammar->wrapTable('my_schema.view'))
                    ->then(Sql::raw(' (name) as select 1')),
            );
            await $db->statement(
                Sql::raw('create view ')
                    ->then($grammar->wrapTable('my_view'))
                    ->then(Sql::raw(' (name) as select 1')),
            );

            self::assertTrue(await $schema->hasView('my_schema.view'));
            self::assertTrue(await $schema->hasView('my_view'));
            self::assertTrue(
                await $schema->hasColumn('my_schema.view', 'name'),
            );
            self::assertTrue(await $schema->hasColumn('my_view', 'name'));
            $current = await $schema->getCurrentSchemaName() ?? 'main';
            $viewName = $prefixed ? 'example_view' : 'view';
            $myViewName = $prefixed ? 'example_my_view' : 'my_view';
            $views = Vec\concat(
                await $schema->getViews($current),
                await $schema->getViews('my_schema'),
            );
            self::assertEquals(
                Vec\sort(vec[$current.'.'.$myViewName, 'my_schema.'.$viewName]),
                Vec\sort(Vec\map($views, $v ==> $v['schema_qualified_name'])),
            );

            await $db->statement(
                Sql::raw('drop view ')
                    ->then($grammar->wrapTable('my_schema.view')),
            );
            await $db->statement(
                Sql::raw('drop view ')->then($grammar->wrapTable('my_view')),
            );

            self::assertFalse(await $schema->hasView('my_schema.view'));
            self::assertFalse(await $schema->hasView('my_view'));
            self::assertEmpty(await $schema->getViews('my_schema'));
        });
    }
}
