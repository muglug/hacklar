namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, ForeignIdColumnDefinition};
use type Illuminate\Database\Schema\Grammars\{GrammarConfig, MySqlGrammar};

/**
 * Port of laravel/framework tests/Database/DatabaseMySqlSchemaGrammarTest.php.
 *
 * A Blueprint takes the schema grammar instead of a connection double;
 * charset, collation, engine and the table prefix come from the grammar
 * config. Raw expressions are Expression(Sql::raw(...)) since raw SQL is
 * built only from literals.
 *
 * Charset and engine names are written as quoted identifiers, since
 * configured names are not SQL literals (testBasicCreateTable,
 * testEngineCreateTable, testCharsetCollationCreateTable,
 * testAutoIncrementStartingValue, testAddingGeneratedColumnWithCharset).
 * Comments are quoted by doubling single quotes rather than with
 * backslashes (testAddingComment); MySQL reads both the same way.
 *
 * Left out:
 * - testAddingString with a backed enum default, testCreateDatabase's second
 *   connection: enum defaults; one config is enough.
 * - testAddingDate*, testAddingYear*, *On57: MySQL 5.7 branches; the
 *   grammar assumes MySQL 8.0.13+ and always writes expression defaults.
 * - testAddingEnum, testAddingSet, testAddingJson, testAddingJsonb,
 *   testCreateTableWith{Virtual,Stored}AsColumn*: enum/set lists and
 *   JSON selectors.
 * - testDropAllTablesWithPrefixAndSchema, testDropAllViewsWithPrefixAndSchema:
 *   schema-qualified names in the drop lists.
 * - testGrammarsAreMacroable: no macros.
 */
final class DatabaseMySqlSchemaGrammarTest extends TestCase {
    private static function grammar(
        GrammarConfig $config = shape(),
    ): MySqlGrammar {
        return new MySqlGrammar($config);
    }

    private static function sql(Blueprint $blueprint): vec<string> {
        return Vec\map($blueprint->toSql(), $statement ==> $statement->text());
    }

    public function testAddColumnsWithMultipleAutoIncrementStartingValue(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id()->from(100);
        $blueprint->string('name')->from(200);
        $statements = self::sql($blueprint);

        self::assertEquals(
            vec[
                'alter table `users` add `id` bigint unsigned not null auto_increment primary key',
                'alter table `users` add `name` varchar(255) not null',
                'alter table `users` auto_increment = 100',
            ],
            $statements,
        );
    }

    public function testBasicCreateTableWithPrefix(): void {
        $blueprint =
            new Blueprint(self::grammar(shape('prefix' => 'prefix_')), 'users');
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table `prefix_users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null)',
            $statements[0],
        );
    }

    public function testCreateTemporaryTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->temporary();
        $blueprint->increments('id');
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create temporary table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null)',
            $statements[0],
        );
    }

    public function testDropTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->drop();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop table `users`', $statements[0]);
    }

    public function testDropTableIfExists(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropIfExists();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop table if exists `users`', $statements[0]);
    }

    public function testDropColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropColumn('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('alter table `users` drop `foo`', $statements[0]);

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropColumn(vec['foo', 'bar']);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `foo`, drop `bar`',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropColumn('foo', 'bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `foo`, drop `bar`',
            $statements[0],
        );
    }

    public function testDropPrimary(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropPrimary();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop primary key',
            $statements[0],
        );
    }

    public function testDropUnique(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropUnique('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop index `foo`',
            $statements[0],
        );
    }

    public function testDropIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropIndex('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop index `foo`',
            $statements[0],
        );
    }

    public function testDropSpatialIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->dropSpatialIndex(vec['coordinates']);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` drop index `geo_coordinates_spatialindex`',
            $statements[0],
        );
    }

    public function testDropForeign(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropForeign('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop foreign key `foo`',
            $statements[0],
        );
    }

    public function testDropTimestamps(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropTimestamps();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `created_at`, drop `updated_at`',
            $statements[0],
        );
    }

    public function testDropTimestampsTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropTimestampsTz();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `created_at`, drop `updated_at`',
            $statements[0],
        );
    }

    public function testDropMorphs(): void {
        $blueprint = new Blueprint(self::grammar(), 'photos');
        $blueprint->dropMorphs('imageable');
        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        self::assertSame(
            'alter table `photos` drop index `photos_imageable_type_imageable_id_index`',
            $statements[0],
        );
        self::assertSame(
            'alter table `photos` drop `imageable_type`, drop `imageable_id`',
            $statements[1],
        );
    }

    public function testRenameTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->rename('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('rename table `users` to `foo`', $statements[0]);
    }

    public function testAddingPrimaryKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->primary('foo', 'bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add primary key (`foo`)',
            $statements[0],
        );
    }

    public function testAddingPrimaryKeyWithAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->primary('foo', 'bar', 'hash');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add primary key using hash(`foo`)',
            $statements[0],
        );
    }

    public function testAddingUniqueKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->unique('foo', 'bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add unique `bar`(`foo`)',
            $statements[0],
        );
    }

    public function testAddingIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index(vec['foo', 'bar'], 'baz');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `baz`(`foo`, `bar`)',
            $statements[0],
        );
    }

    public function testAddingIndexWithAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index(vec['foo', 'bar'], 'baz', 'hash');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `baz` using hash(`foo`, `bar`)',
            $statements[0],
        );
    }

    public function testAddingFulltextIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->fullText('body');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add fulltext `users_body_fulltext`(`body`)',
            $statements[0],
        );
    }

    public function testAddingSpatialIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->spatialIndex('coordinates');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add spatial index `geo_coordinates_spatialindex`(`coordinates`)',
            $statements[0],
        );
    }

    public function testAddingFluentSpatialIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'point')->spatialIndex();
        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        self::assertSame(
            'alter table `geo` add spatial index `geo_coordinates_spatialindex`(`coordinates`)',
            $statements[1],
        );
    }

    public function testAddingRawIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->rawIndex(
            new Expression(Sql::raw('(function(column))')),
            'raw_index',
        );
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `raw_index`((function(column)))',
            $statements[0],
        );
    }

    public function testAddingForeignKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('foo_id')->references('id')->on('orders');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_foo_id_foreign` foreign key (`foo_id`) references `orders` (`id`)',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('foo_id')
            ->references('id')
            ->on('orders')
            ->cascadeOnDelete();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_foo_id_foreign` foreign key (`foo_id`) references `orders` (`id`) on delete cascade',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('foo_id')
            ->references('id')
            ->on('orders')
            ->cascadeOnUpdate();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_foo_id_foreign` foreign key (`foo_id`) references `orders` (`id`) on update cascade',
            $statements[0],
        );
    }

    public function testAddingIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->increments('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `id` int unsigned not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingSmallIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallIncrements('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `id` smallint unsigned not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `id` bigint unsigned not null auto_increment primary key',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` bigint unsigned not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingForeignIdSpecifyingIndexNameInConstraint(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreignId('company_id')
            ->constrained(null, null, 'my_index');
        $statements = self::sql($blueprint);
        self::assertSame(
            vec[
                'alter table `users` add `company_id` bigint unsigned not null',
                'alter table `users` add constraint `my_index` foreign key (`company_id`) references `companies` (`id`)',
            ],
            $statements,
        );
    }

    public function testAddingBigIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigIncrements('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `id` bigint unsigned not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingColumnInTableFirst(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name')->first();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `name` varchar(255) not null first',
            $statements[0],
        );
    }

    public function testAddingColumnAfterAnotherColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name')->after('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `name` varchar(255) not null after `foo`',
            $statements[0],
        );
    }

    public function testAddingMultipleColumnsAfterAnotherColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->after('foo', $blueprint ==> {
            $blueprint->string('one');
            $blueprint->string('two');
        });
        $blueprint->string('three');
        $statements = self::sql($blueprint);
        self::assertCount(3, $statements);
        self::assertSame(
            vec[
                'alter table `users` add `one` varchar(255) not null after `foo`',
                'alter table `users` add `two` varchar(255) not null after `one`',
                'alter table `users` add `three` varchar(255) not null',
            ],
            $statements,
        );
    }

    public function testAddingGeneratedColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('price - 5')));
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('price - 5')));
        $statements = self::sql($blueprint);

        self::assertCount(3, $statements);
        self::assertSame(
            vec[
                'alter table `products` add `price` int not null',
                'alter table `products` add `discounted_virtual` int as (price - 5)',
                'alter table `products` add `discounted_stored` int as (price - 5) stored',
            ],
            $statements,
        );

        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('price - 5')))
            ->nullable(false);
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('price - 5')))
            ->nullable(false);
        $statements = self::sql($blueprint);

        self::assertCount(3, $statements);
        self::assertSame(
            vec[
                'alter table `products` add `price` int not null',
                'alter table `products` add `discounted_virtual` int as (price - 5) not null',
                'alter table `products` add `discounted_stored` int as (price - 5) stored not null',
            ],
            $statements,
        );
    }

    public function testAddingGeneratedColumnByExpression(): void {
        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('price - 5')));
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('price - 5')));
        $statements = self::sql($blueprint);

        self::assertCount(3, $statements);
        self::assertSame(
            vec[
                'alter table `products` add `price` int not null',
                'alter table `products` add `discounted_virtual` int as (price - 5)',
                'alter table `products` add `discounted_stored` int as (price - 5) stored',
            ],
            $statements,
        );
    }

    public function testAddingInvisibleColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('secret', 64)->nullable(false)->invisible();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `secret` varchar(64) not null invisible',
            $statements[0],
        );
    }

    public function testAddingText(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->text('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` text not null',
            $statements[0],
        );
    }

    public function testAddingBigInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` bigint not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` bigint not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->integer('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` int not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->integer('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` int not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingIncrementsWithStartingValues(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id()->startingValue(1000);
        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        self::assertSame(
            'alter table `users` add `id` bigint unsigned not null auto_increment primary key',
            $statements[0],
        );
        self::assertSame(
            'alter table `users` auto_increment = 1000',
            $statements[1],
        );
    }

    public function testAddingMediumInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->mediumInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` mediumint not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->mediumInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` mediumint not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingSmallInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` smallint not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` smallint not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingTinyInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->tinyInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` tinyint not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->tinyInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` tinyint not null auto_increment primary key',
            $statements[0],
        );
    }

    public function testAddingFloat(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->float('foo', 5);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` float(5) not null',
            $statements[0],
        );
    }

    public function testAddingDouble(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->double('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` double not null',
            $statements[0],
        );
    }

    public function testAddingDecimal(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->decimal('foo', 5, 2);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` decimal(5, 2) not null',
            $statements[0],
        );
    }

    public function testAddingBoolean(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->boolean('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` tinyint(1) not null',
            $statements[0],
        );
    }

    public function testAddingDateTime(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime(1) not null',
            $statements[0],
        );
    }

    public function testAddingDateTimeWithDefaultCurrent(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo')->useCurrent();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime not null default CURRENT_TIMESTAMP',
            $statements[0],
        );
    }

    public function testAddingDateTimeWithOnUpdateCurrent(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo')->useCurrentOnUpdate();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime not null on update CURRENT_TIMESTAMP',
            $statements[0],
        );
    }

    public function testAddingDateTimeWithDefaultCurrentAndOnUpdateCurrent(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo')->useCurrent()->useCurrentOnUpdate();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime not null default CURRENT_TIMESTAMP on update CURRENT_TIMESTAMP',
            $statements[0],
        );
    }

    public function testAddingDateTimeWithDefaultCurrentOnUpdateCurrentAndPrecision(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('foo', 3)->useCurrent()->useCurrentOnUpdate();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime(3) not null default CURRENT_TIMESTAMP(3) on update CURRENT_TIMESTAMP(3)',
            $statements[0],
        );
    }

    public function testAddingDateTimeTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTimeTz('foo', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime(1) not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTimeTz('foo');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` datetime not null',
            $statements[0],
        );
    }

    public function testAddingTime(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->time('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` time not null',
            $statements[0],
        );
    }

    public function testAddingTimeWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->time('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` time(1) not null',
            $statements[0],
        );
    }

    public function testAddingTimeTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timeTz('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` time not null',
            $statements[0],
        );
    }

    public function testAddingTimeTzWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timeTz('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` time(1) not null',
            $statements[0],
        );
    }

    public function testAddingTimestamp(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp not null',
            $statements[0],
        );
    }

    public function testAddingTimestampWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp(1) not null',
            $statements[0],
        );
    }

    public function testAddingTimestampWithDefault(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at')->default('2015-07-22 11:43:17');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            "alter table `users` add `created_at` timestamp not null default '2015-07-22 11:43:17'",
            $statements[0],
        );
    }

    public function testAddingTimestampWithDefaultCurrentSpecifyingPrecision(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at', 1)->useCurrent();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp(1) not null default CURRENT_TIMESTAMP(1)',
            $statements[0],
        );
    }

    public function testAddingTimestampWithOnUpdateCurrentSpecifyingPrecision(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at', 1)->useCurrentOnUpdate();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp(1) not null on update CURRENT_TIMESTAMP(1)',
            $statements[0],
        );
    }

    public function testAddingTimestampWithDefaultCurrentAndOnUpdateCurrentSpecifyingPrecision(
    ): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at', 1)
            ->useCurrent()
            ->useCurrentOnUpdate();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp(1) not null default CURRENT_TIMESTAMP(1) on update CURRENT_TIMESTAMP(1)',
            $statements[0],
        );
    }

    public function testAddingTimestampTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampTz('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp not null',
            $statements[0],
        );
    }

    public function testAddingTimestampTzWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampTz('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `created_at` timestamp(1) not null',
            $statements[0],
        );
    }

    public function testAddingTimeStampTzWithDefault(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampTz('created_at')->default('2015-07-22 11:43:17');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            "alter table `users` add `created_at` timestamp not null default '2015-07-22 11:43:17'",
            $statements[0],
        );
    }

    public function testAddingTimestamps(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamps();
        $statements = self::sql($blueprint);
        self::assertCount(2, $statements);
        self::assertSame(
            vec[
                'alter table `users` add `created_at` timestamp null',
                'alter table `users` add `updated_at` timestamp null',
            ],
            $statements,
        );
    }

    public function testAddingTimestampsTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampsTz();
        $statements = self::sql($blueprint);
        self::assertCount(2, $statements);
        self::assertSame(
            vec[
                'alter table `users` add `created_at` timestamp null',
                'alter table `users` add `updated_at` timestamp null',
            ],
            $statements,
        );
    }

    public function testAddingRememberToken(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->rememberToken();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `remember_token` varchar(100) null',
            $statements[0],
        );
    }

    public function testAddingBinary(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->binary('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` blob not null',
            $statements[0],
        );
    }

    public function testAddingUuid(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->uuid('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` char(36) not null',
            $statements[0],
        );
    }

    public function testAddingUuidDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->uuid();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `uuid` char(36) not null',
            $statements[0],
        );
    }

    public function testAddingIpAddress(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->ipAddress('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(45) not null',
            $statements[0],
        );
    }

    public function testAddingIpAddressDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->ipAddress();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `ip_address` varchar(45) not null',
            $statements[0],
        );
    }

    public function testAddingMacAddress(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->macAddress('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(17) not null',
            $statements[0],
        );
    }

    public function testAddingMacAddressDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->macAddress();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `mac_address` varchar(17) not null',
            $statements[0],
        );
    }

    public function testAddingGeometry(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` geometry not null',
            $statements[0],
        );
    }

    public function testAddingGeography(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geography('coordinates');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` geometry srid 4326 not null',
            $statements[0],
        );
    }

    public function testAddingPoint(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'point');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` point not null',
            $statements[0],
        );
    }

    public function testAddingPointWithSrid(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'point', 4326);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` point srid 4326 not null',
            $statements[0],
        );
    }

    public function testAddingPointWithSridColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'point', 4326)->after('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` point srid 4326 not null after `id`',
            $statements[0],
        );
    }

    public function testAddingLineString(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'linestring');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` linestring not null',
            $statements[0],
        );
    }

    public function testAddingPolygon(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'polygon');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` polygon not null',
            $statements[0],
        );
    }

    public function testAddingGeometryCollection(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'geometrycollection');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` geometrycollection not null',
            $statements[0],
        );
    }

    public function testAddingMultiPoint(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'multipoint');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` multipoint not null',
            $statements[0],
        );
    }

    public function testAddingMultiLineString(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'multilinestring');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` multilinestring not null',
            $statements[0],
        );
    }

    public function testAddingMultiPolygon(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates', 'multipolygon');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `geo` add `coordinates` multipolygon not null',
            $statements[0],
        );
    }

    public function testAddingComment(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo')
            ->comment("Escape ' when using words like it's");
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "alter table `users` add `foo` varchar(255) not null comment 'Escape '' when using words like it''s'",
            $statements[0],
        );
    }

    public function testAddingVector(): void {
        $blueprint = new Blueprint(self::grammar(), 'embeddings');
        $blueprint->vector('embedding', 384);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `embeddings` add `embedding` vector(384) not null',
            $statements[0],
        );
    }

    public function testDropDatabaseIfExists(): void {
        $statement = self::grammar()
            ->compileDropDatabaseIfExists('my_database_a')
            ->text();

        self::assertSame('drop database if exists `my_database_a`', $statement);

        $statement = self::grammar()
            ->compileDropDatabaseIfExists('my_database_b')
            ->text();

        self::assertSame('drop database if exists `my_database_b`', $statement);
    }

    public function testDropAllTables(): void {
        $statement = self::grammar()
            ->compileDropAllTables(vec['alpha', 'beta', 'gamma'])
            ->text();

        self::assertSame('drop table `alpha`, `beta`, `gamma`', $statement);
    }

    public function testDropAllViews(): void {
        $statement = self::grammar()
            ->compileDropAllViews(vec['alpha', 'beta', 'gamma'])
            ->text();

        self::assertSame('drop view `alpha`, `beta`, `gamma`', $statement);
    }

    public function testAddingColumnWithAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name')->instant();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `name` varchar(255) not null, algorithm=instant',
            $statements[0],
        );
    }

    public function testChangingColumnWithAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name', 100)->change()->instant();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` modify `name` varchar(100) not null, algorithm=instant',
            $statements[0],
        );
    }

    public function testDroppingColumnWithAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropColumn('name')->instant();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `name`, algorithm=instant',
            $statements[0],
        );
    }

    public function testAddingColumnWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name')->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `name` varchar(255) not null, lock=none',
            $statements[0],
        );
    }

    public function testChangingColumnWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name', 100)->change()->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` modify `name` varchar(100) not null, lock=none',
            $statements[0],
        );
    }

    public function testDroppingColumnWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropColumn('name')->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` drop `name`, lock=none',
            $statements[0],
        );
    }

    public function testColumnWithBothAlgorithmAndLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('name')->instant()->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `name` varchar(255) not null, algorithm=instant, lock=none',
            $statements[0],
        );
    }

    public function testAddingIndexWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name')->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `users_name_index`(`name`), lock=none',
            $statements[0],
        );
    }

    public function testAddingUniqueIndexWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->unique('email')->lock('shared');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add unique `users_email_unique`(`email`), lock=shared',
            $statements[0],
        );
    }

    public function testAddingPrimaryKeyWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->primary('id')->lock('exclusive');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add primary key (`id`), lock=exclusive',
            $statements[0],
        );
    }

    public function testAddingForeignKeyWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('user_id')
            ->references('id')
            ->on('accounts')
            ->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_user_id_foreign` foreign key (`user_id`) references `accounts` (`id`), lock=none',
            $statements[0],
        );
    }

    public function testAddingFullTextIndexWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->fullText('content')->lock('shared');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add fulltext `users_content_fulltext`(`content`), lock=shared',
            $statements[0],
        );
    }

    public function testAddingSpatialIndexWithLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->spatialIndex('location')->lock('default');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add spatial index `users_location_spatialindex`(`location`), lock=default',
            $statements[0],
        );
    }

    public function testIndexWithAlgorithmAndLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name', 'custom_idx')
            ->algorithm('btree')
            ->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `custom_idx` using btree(`name`), lock=none',
            $statements[0],
        );
    }

    public function testAddingIndexWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name')->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `users_name_index`(`name`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingUniqueIndexWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->unique('email')->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add unique `users_email_unique`(`email`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingPrimaryKeyWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->primary('id')->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add primary key (`id`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingForeignKeyWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('user_id')
            ->references('id')
            ->on('accounts')
            ->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_user_id_foreign` foreign key (`user_id`) references `accounts` (`id`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingFullTextIndexWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->fullText('content')->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add fulltext `users_content_fulltext`(`content`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingSpatialIndexWithInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->spatialIndex('location')->inplace();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add spatial index `users_location_spatialindex`(`location`), algorithm=inplace',
            $statements[0],
        );
    }

    public function testAddingIndexWithInplaceAlgorithmAndLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name')->inplace()->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `users_name_index`(`name`), algorithm=inplace, lock=none',
            $statements[0],
        );
    }

    public function testAddingPrimaryKeyWithInplaceAlgorithmAndLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->primary('id')->inplace()->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add primary key (`id`), algorithm=inplace, lock=none',
            $statements[0],
        );
    }

    public function testAddingForeignKeyWithInplaceAlgorithmAndLock(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->foreign('user_id')
            ->references('id')
            ->on('accounts')
            ->inplace()
            ->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add constraint `users_user_id_foreign` foreign key (`user_id`) references `accounts` (`id`), algorithm=inplace, lock=none',
            $statements[0],
        );
    }

    public function testAddingIndexWithoutInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name')->inplace(false);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `users_name_index`(`name`)',
            $statements[0],
        );
    }

    public function testAddingIndexWithIndexTypeAndInplaceAlgorithm(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index('name', 'custom_idx')
            ->algorithm('btree')
            ->inplace()
            ->lock('none');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add index `custom_idx` using btree(`name`), algorithm=inplace, lock=none',
            $statements[0],
        );
    }

    public function testCompileForeignKeysConstrainsReferentialConstraints(
    ): void {
        $grammar = self::grammar();

        $sql = $grammar->compileForeignKeys(null, 'users')->text();
        self::assertStringContainsString(
            "where kc.table_schema = schema() and kc.table_name = 'users' and kc.referenced_table_name is not null",
            $sql,
        );
        self::assertStringContainsString(
            "and rc.constraint_schema = schema() and rc.table_name = 'users' ",
            $sql,
        );

        $sql = $grammar->compileForeignKeys('my_schema', 'users')->text();
        self::assertStringContainsString(
            "where kc.table_schema = 'my_schema' and kc.table_name = 'users' and kc.referenced_table_name is not null",
            $sql,
        );
        self::assertStringContainsString(
            "and rc.constraint_schema = 'my_schema' and rc.table_name = 'users' ",
            $sql,
        );
    }

    public function testBasicCreateTable(): void {
        $blueprint = new Blueprint(
            self::grammar(
                shape('charset' => 'utf8', 'collation' => 'utf8_unicode_ci'),
            ),
            'users',
        );
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null) default character set `utf8` collate 'utf8_unicode_ci'",
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->increments('id');
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        self::assertSame(
            vec[
                'alter table `users` add `id` int unsigned not null auto_increment primary key',
                'alter table `users` add `email` varchar(255) not null',
            ],
            $statements,
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->uuid('id')->primary();

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table `users` (`id` char(36) not null, primary key (`id`))',
            $statements[0],
        );
    }

    public function testAutoIncrementStartingValue(): void {
        $blueprint = new Blueprint(
            self::grammar(
                shape('charset' => 'utf8', 'collation' => 'utf8_unicode_ci'),
            ),
            'users',
        );
        $blueprint->create();
        $blueprint->increments('id')->startingValue(1000);
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null) default character set `utf8` collate 'utf8_unicode_ci'",
            $statements[0],
        );
        self::assertSame(
            'alter table `users` auto_increment = 1000',
            $statements[1],
        );
    }

    public function testEngineCreateTable(): void {
        $config = shape('charset' => 'utf8', 'collation' => 'utf8_unicode_ci');
        $blueprint = new Blueprint(self::grammar($config), 'users');
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');
        $blueprint->engine('InnoDB');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null) default character set `utf8` collate 'utf8_unicode_ci' engine = `InnoDB`",
            $statements[0],
        );

        $config['engine'] = 'InnoDB';
        $blueprint = new Blueprint(self::grammar($config), 'users');
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null) default character set `utf8` collate 'utf8_unicode_ci' engine = `InnoDB`",
            $statements[0],
        );
    }

    public function testCharsetCollationCreateTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');
        $blueprint->charset('utf8mb4');
        $blueprint->collation('utf8mb4_unicode_ci');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) not null) default character set `utf8mb4` collate 'utf8mb4_unicode_ci'",
            $statements[0],
        );

        $blueprint = new Blueprint(
            self::grammar(
                shape('charset' => 'utf8', 'collation' => 'utf8_unicode_ci'),
            ),
            'users',
        );
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email')
            ->charset('utf8mb4')
            ->collation('utf8mb4_unicode_ci');

        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            "create table `users` (`id` int unsigned not null auto_increment primary key, `email` varchar(255) character set `utf8mb4` collate 'utf8mb4_unicode_ci' not null) default character set `utf8` collate 'utf8_unicode_ci'",
            $statements[0],
        );
    }

    public function testAddingString(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(255) not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo', 100);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(100) not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo', 100)->nullable()->default('bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(100) null default \'bar\'',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo', 100)
            ->nullable()
            ->default(new Expression(Sql::raw('CURRENT TIMESTAMP')));
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` add `foo` varchar(100) null default CURRENT TIMESTAMP',
            $statements[0],
        );
    }

    public function testCreateDatabase(): void {
        $statement = self::grammar(
            shape(
                'charset' => 'utf8mb4_foo',
                'collation' => 'utf8mb4_unicode_ci_foo',
            ),
        )->compileCreateDatabase('my_database_a')
            ->text();

        self::assertSame(
            'create database `my_database_a` default character set `utf8mb4_foo` default collate `utf8mb4_unicode_ci_foo`',
            $statement,
        );
    }

    public function testRenameIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->renameIndex('foo', 'bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table `users` rename index `foo` to `bar`',
            $statements[0],
        );
    }

    public function testAddingGeneratedColumnWithCharset(): void {
        $blueprint = new Blueprint(self::grammar(), 'links');
        $blueprint->string('url', 2083)->charset('ascii');
        $blueprint->string('url_hash_virtual', 64)
            ->virtualAs(new Expression(Sql::raw('sha2(url, 256)')))
            ->charset('ascii');
        $blueprint->string('url_hash_stored', 64)
            ->storedAs(new Expression(Sql::raw('sha2(url, 256)')))
            ->charset('ascii');
        $statements = self::sql($blueprint);

        self::assertCount(3, $statements);
        self::assertSame(
            vec[
                'alter table `links` add `url` varchar(2083) character set `ascii` not null',
                'alter table `links` add `url_hash_virtual` varchar(64) character set `ascii` as (sha2(url, 256))',
                'alter table `links` add `url_hash_stored` varchar(64) character set `ascii` as (sha2(url, 256)) stored',
            ],
            $statements,
        );
    }

    public function testAddingForeignID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $foreignId = $blueprint->foreignId('foo');
        $blueprint->foreignId('company_id')->constrained();
        $blueprint->foreignId('laravel_idea_id')->constrained();
        $blueprint->foreignId('team_id')->references('id')->on('teams');
        $blueprint->foreignId('team_column_id')->constrained('teams');

        $statements = self::sql($blueprint);

        self::assertInstanceOf(ForeignIdColumnDefinition::class, $foreignId);
        self::assertSame(
            vec[
                'alter table `users` add `foo` bigint unsigned not null',
                'alter table `users` add `company_id` bigint unsigned not null',
                'alter table `users` add constraint `users_company_id_foreign` foreign key (`company_id`) references `companies` (`id`)',
                'alter table `users` add `laravel_idea_id` bigint unsigned not null',
                'alter table `users` add constraint `users_laravel_idea_id_foreign` foreign key (`laravel_idea_id`) references `laravel_ideas` (`id`)',
                'alter table `users` add `team_id` bigint unsigned not null',
                'alter table `users` add constraint `users_team_id_foreign` foreign key (`team_id`) references `teams` (`id`)',
                'alter table `users` add `team_column_id` bigint unsigned not null',
                'alter table `users` add constraint `users_team_column_id_foreign` foreign key (`team_column_id`) references `teams` (`id`)',
            ],
            $statements,
        );
    }

    public function testAddingForeignUuid(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $foreignUuid = $blueprint->foreignUuid('foo');
        $blueprint->foreignUuid('company_id')->constrained();
        $blueprint->foreignUuid('laravel_idea_id')->constrained();
        $blueprint->foreignUuid('team_id')->references('id')->on('teams');
        $blueprint->foreignUuid('team_column_id')->constrained('teams');

        $statements = self::sql($blueprint);

        self::assertInstanceOf(ForeignIdColumnDefinition::class, $foreignUuid);
        self::assertSame(
            vec[
                'alter table `users` add `foo` char(36) not null',
                'alter table `users` add `company_id` char(36) not null',
                'alter table `users` add constraint `users_company_id_foreign` foreign key (`company_id`) references `companies` (`id`)',
                'alter table `users` add `laravel_idea_id` char(36) not null',
                'alter table `users` add constraint `users_laravel_idea_id_foreign` foreign key (`laravel_idea_id`) references `laravel_ideas` (`id`)',
                'alter table `users` add `team_id` char(36) not null',
                'alter table `users` add constraint `users_team_id_foreign` foreign key (`team_id`) references `teams` (`id`)',
                'alter table `users` add `team_column_id` char(36) not null',
                'alter table `users` add constraint `users_team_column_id_foreign` foreign key (`team_column_id`) references `teams` (`id`)',
            ],
            $statements,
        );
    }
}

<<__EntryPoint>>
async function database_mysql_schema_grammar_test(): Awaitable<void> {
    await (new DatabaseMySqlSchemaGrammarTest())->run();
}
