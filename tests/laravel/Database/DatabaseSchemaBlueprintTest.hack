namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\{Str, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, Builder};
use type Illuminate\Database\Schema\Grammars\{
    Grammar,
    GrammarConfig,
    MariaDbGrammar,
    MySqlGrammar,
    SQLiteGrammar,
};

/**
 * Port of laravel/framework tests/Database/DatabaseSchemaBlueprintTest.php.
 *
 * A Blueprint takes a schema grammar instead of a connection, so the
 * connection doubles become grammars; the table prefix comes from the
 * grammar's config. SQLite statements print identifiers with backticks,
 * which the test turns into double quotes to keep Laravel's expected SQL.
 * Raw columns take an Expression rather than a string.
 *
 * Left out:
 * - Postgres and SQL Server assertions: those grammars are not ported.
 * - testToSqlRunsCommandsFromBlueprint, testMacroable: mocks and macros.
 * - testDefaultCurrentDate, testDefaultCurrentYear, testRenameColumn,
 *   testNativeRenameColumnOn*, testNativeColumnModifyingOnMySql: they
 *   switch on the server version; the grammars assume MySQL 8.0.13+,
 *   MariaDB 10.7+ and SQLite 3.35+ (covered by the grammar tests).
 * - testGenerateRelationshipColumn*, testGenerate*RelationshipConstrained*,
 *   testDrop*RelationshipColumn*: foreignIdFor() takes a generated model
 *   instance, not a class name, and the fixtures are PHP models.
 * - testColumnDefault: backed-enum defaults; defaults are scalars or
 *   expressions.
 *
 * Added: testDefinitionsAreFluent covers the Fluent attribute API that
 * Laravel's ColumnDefinition, IndexDefinition and ForeignKeyDefinition
 * inherit, which here reads and writes their typed properties.
 */
final class DatabaseSchemaBlueprintTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Builder::$defaultMorphKeyType = 'int';
    }

    private static function grammar(
        GrammarConfig $config = shape(),
        string $name = 'MySql',
    ): Grammar {
        $config['prefix_indexes'] = true;
        switch ($name) {
            case 'MariaDb':
                return new MariaDbGrammar($config);
            case 'SQLite':
                return new SQLiteGrammar($config);
            default:
                return new MySqlGrammar($config);
        }
    }

    private static function blueprint(
        string $grammar,
        string $table,
        (function(Blueprint): void) $callback,
    ): Blueprint {
        return
            new Blueprint(self::grammar(shape(), $grammar), $table, $callback);
    }

    private static function sql(
        Blueprint $blueprint,
        string $grammar,
    ): vec<string> {
        $sqlite = $grammar === 'SQLite';
        return Vec\map(
            $blueprint->toSql(),
            $statement ==> $sqlite
                ? Str\replace($statement->text(), '`', '"')
                : $statement->text(),
        );
    }

    public function testIndexDefaultNames(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->unique(vec['foo', 'bar']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'users_foo_bar_unique',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('foo');
        $commands = $blueprint->getCommands();
        self::assertSame(
            'users_foo_index',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->spatialIndex('coordinates');
        $commands = $blueprint->getCommands();
        self::assertSame(
            'geo_coordinates_spatialindex',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );
    }

    public function testIndexDefaultNamesWhenPrefixSupplied(): void {
        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'users');
        $blueprint->unique(vec['foo', 'bar']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_users_foo_bar_unique',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'users');
        $blueprint->index('foo');
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_users_foo_index',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'geo');
        $blueprint->spatialIndex('coordinates');
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_geo_coordinates_spatialindex',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );
    }

    public function testDropIndexDefaultNames(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropUnique(vec['foo', 'bar']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'users_foo_bar_unique',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropIndex(vec['foo']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'users_foo_index',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->dropSpatialIndex(vec['coordinates']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'geo_coordinates_spatialindex',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );
    }

    public function testDropIndexDefaultNamesWhenPrefixSupplied(): void {
        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'users');
        $blueprint->dropUnique(vec['foo', 'bar']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_users_foo_bar_unique',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'users');
        $blueprint->dropIndex(vec['foo']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_users_foo_index',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );

        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'geo');
        $blueprint->dropSpatialIndex(vec['coordinates']);
        $commands = $blueprint->getCommands();
        self::assertSame(
            'prefix_geo_coordinates_spatialindex',
            ($commands[0] as \HackCompat\Database\SchemaCommand)->index,
        );
    }

    public function testDefaultCurrentDateTime(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'users', $table ==> {
                $table->dateTime('created')->useCurrent();
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `users` add `created` datetime not null default CURRENT_TIMESTAMP',
            ],
            $getSql('MySql'),
        );
        self::assertEquals(
            vec[
                'alter table "users" add column "created" datetime not null default CURRENT_TIMESTAMP',
            ],
            $getSql('SQLite'),
        );
    }

    public function testDefaultCurrentTimestamp(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'users', $table ==> {
                $table->timestamp('created')->useCurrent();
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `users` add `created` timestamp not null default CURRENT_TIMESTAMP',
            ],
            $getSql('MySql'),
        );
        self::assertEquals(
            vec[
                'alter table "users" add column "created" datetime not null default CURRENT_TIMESTAMP',
            ],
            $getSql('SQLite'),
        );
    }

    public function testRemoveColumn(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'users', $table ==> {
                $table->string('foo');
                $table->string('remove_this');
                $table->removeColumn('remove_this');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec['alter table `users` add `foo` varchar(255) not null'],
            $getSql('MySql'),
        );
    }

    public function testDropColumn(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'users', $table ==> {
                $table->dropColumn('foo');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec['alter table `users` drop `foo`'],
            $getSql('MySql'),
        );
        self::assertEquals(
            vec['alter table "users" drop column "foo"'],
            $getSql('SQLite'),
        );
    }

    public function testDefaultUsingIdMorph(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->morphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) not null',
                'alter table `comments` add `commentable_id` bigint unsigned not null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefaultUsingNullableIdMorph(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->nullableMorphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) null',
                'alter table `comments` add `commentable_id` bigint unsigned null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefaultUsingUuidMorph(): void {
        Builder::defaultMorphKeyType('uuid');

        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->morphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) not null',
                'alter table `comments` add `commentable_id` char(36) not null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefaultUsingNullableUuidMorph(): void {
        Builder::defaultMorphKeyType('uuid');

        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->nullableMorphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) null',
                'alter table `comments` add `commentable_id` char(36) null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefaultUsingUlidMorph(): void {
        Builder::defaultMorphKeyType('ulid');

        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->morphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) not null',
                'alter table `comments` add `commentable_id` char(26) not null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefaultUsingNullableUlidMorph(): void {
        Builder::defaultMorphKeyType('ulid');

        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'comments', $table ==> {
                $table->nullableMorphs('commentable');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `comments` add `commentable_type` varchar(255) null',
                'alter table `comments` add `commentable_id` char(26) null',
                'alter table `comments` add index `comments_commentable_type_commentable_id_index`(`commentable_type`, `commentable_id`)',
            ],
            $getSql('MySql'),
        );
    }

    public function testTinyTextColumn(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'posts', $table ==> {
                $table->tinyText('note');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec['alter table `posts` add `note` tinytext not null'],
            $getSql('MySql'),
        );
        self::assertEquals(
            vec['alter table "posts" add column "note" text not null'],
            $getSql('SQLite'),
        );
    }

    public function testTinyTextNullableColumn(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'posts', $table ==> {
                $table->tinyText('note')->nullable();
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec['alter table `posts` add `note` tinytext null'],
            $getSql('MySql'),
        );
        self::assertEquals(
            vec['alter table "posts" add column "note" text'],
            $getSql('SQLite'),
        );
    }

    public function testRawColumn(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'posts', $table ==> {
                $table->rawColumn(
                    'legacy_boolean',
                    new Expression(Sql::raw('INT(1)')),
                )
                    ->nullable();
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `posts` add `legacy_boolean` INT(1) null',
            ],
            $getSql('MySql'),
        );

        self::assertEquals(
            vec[
                'alter table "posts" add column "legacy_boolean" INT(1)',
            ],
            $getSql('SQLite'),
        );
    }

    public function testTableComment(): void {
        $getSql = (string $grammar) ==> {
            return self::blueprint($grammar, 'posts', $table ==> {
                $table->comment('Look at my comment, it is amazing');
            })
                |> self::sql($$, $grammar);
        };

        self::assertEquals(
            vec[
                'alter table `posts` comment = \'Look at my comment, it is amazing\'',
            ],
            $getSql('MySql'),
        );
    }

    public function testDefinitionsAreFluent(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $column = $blueprint->string('name', 100)->nullable()->comment('Name');
        self::assertSame(
            dict[
                'type' => 'string',
                'name' => 'name',
                'length' => 100,
                'nullable' => true,
                'comment' => 'Name',
            ],
            $column->getAttributes(),
        );
        self::assertSame('Name', $column->get('comment'));
        self::assertSame('fallback', $column->get('charset', 'fallback'));
        self::assertTrue($column->has('nullable'));
        self::assertFalse($column->has('charset'));
        self::assertTrue($column->offsetExists('length'));

        $column->set('charset', 'utf8mb4')->set('unsigned', true);
        self::assertSame('utf8mb4', $column->charset);
        self::assertTrue($column->unsigned);
        $column->offsetUnset('charset');
        self::assertNull($column->charset);

        // Attributes a definition does not declare are kept, as Fluent
        // keeps them.
        $column->set('extra.depth', 2);
        self::assertSame(2, $column->get('extra.depth'));
        self::assertSame(
            dict['name' => 'name', 'length' => 100],
            $column->only(vec['name', 'length']),
        );
        $column->when(true, ($column, $_) ==> $column->set('first', true));
        self::assertTrue($column->first);

        $made = \Illuminate\Database\Schema\ColumnDefinition::make(
            dict['type' => 'integer', 'name' => 'votes', 'unsigned' => true],
        );
        self::assertSame('votes', $made->name);
        self::assertTrue($made->unsigned);
        self::assertSame(
            '{"type":"integer","name":"votes","unsigned":true}',
            $made->toJson(),
        );

        $index = $blueprint->unique('email')->online()->nullsNotDistinct();
        self::assertSame('users_email_unique', $index->get('index'));
        self::assertTrue($index->online);
        self::assertSame(true, $index->value('nullsNotDistinct'));

        $foreign = $blueprint->foreign('user_id')
            ->references('id')
            ->on('users')
            ->deferrable();
        self::assertSame(vec['id'], $foreign->get('references'));
        self::assertSame('users', $foreign->get('on'));
        self::assertSame(true, $foreign->get('deferrable'));
        $foreign->fill(dict['onDelete' => 'cascade']);
        self::assertSame('cascade', $foreign->onDelete);
    }
}

<<__EntryPoint>>
async function database_schema_blueprint_test(): Awaitable<void> {
    await (new DatabaseSchemaBlueprintTest())->run();
}
