namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\{Str, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, ForeignIdColumnDefinition};
use type Illuminate\Database\Schema\Grammars\SQLiteGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseSQLiteSchemaGrammarTest.php.
 *
 * A Blueprint takes the schema grammar instead of a connection double, and
 * the table prefix comes from the grammar config. Statements print
 * identifiers with backticks (SQLite accepts them); the test turns them
 * into double quotes to keep Laravel's expected SQL. Raw expressions are
 * Expression(Sql::raw(...)) since raw SQL is built only from literals.
 *
 * Left out:
 * - testDropColumn, testRenamingAndChangingColumnsWork*, testDropSpatialIndex
 *   and testAddingSpatialIndex variants: they use a SQLiteBuilder double
 *   for the table rebuild, which is not ported (the grammar throws for
 *   alter commands outside create).
 * - testRenameIndex: SQLite renameIndex reads the index from the database.
 * - testAddingForeignID, testAddingForeignIdSpecifyingIndexNameInConstraint,
 *   testAddingForeignUuid: covered for MySQL; they compare foreign key
 *   commands built from an SQLite builder double.
 * - testAddingEnum, testAddingJson*, testAddingNativeJson*,
 *   testCreateTableWith{Virtual,Stored}AsColumn*: enum check constraints
 *   and JSON paths need string interpolation of values into DDL; JSON
 *   selectors are not wrapped.
 * - testGrammarsAreMacroable: no macros.
 */
final class DatabaseSQLiteSchemaGrammarTest extends TestCase {
    private static function grammar(): SQLiteGrammar {
        return new SQLiteGrammar();
    }

    private static function sql(Blueprint $blueprint): vec<string> {
        return Vec\map(
            $blueprint->toSql(),
            $statement ==> Str\replace($statement->text(), '`', '"'),
        );
    }

    // Added: the table listing for SQLite before 3.37.
    public function testCompileLegacyTables(): void {
        self::assertSame(
            "select name, 'main' as schema from \"main\".sqlite_master where type = 'table' and name not like 'sqlite\\_%' escape '\\' order by name",
            Str\replace(
                self::grammar()->compileLegacyTables('main')->text(),
                '`',
                '"',
            ),
        );
        self::assertSame(
            "select m.tbl_name as name, 'main' as schema, sum(s.pgsize) as size from \"main\".sqlite_master as m join dbstat('main') as s on s.name = m.name where m.type in ('table', 'index') and m.tbl_name not like 'sqlite\\_%' escape '\\' group by m.tbl_name order by m.tbl_name",
            Str\replace(
                self::grammar()->compileLegacyTables('main', true)->text(),
                '`',
                '"',
            ),
        );
    }

    public function testBasicCreateTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->increments('id');
        $blueprint->string('email');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table "users" ("id" integer primary key autoincrement not null, "email" varchar not null)',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->increments('id');
        $blueprint->string('email');
        $statements = self::sql($blueprint);

        self::assertCount(2, $statements);
        $expected = vec[
            'alter table "users" add column "id" integer primary key autoincrement not null',
            'alter table "users" add column "email" varchar not null',
        ];
        self::assertEquals($expected, $statements);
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
            'create temporary table "users" ("id" integer primary key autoincrement not null, "email" varchar not null)',
            $statements[0],
        );
    }

    public function testDropTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->drop();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop table "users"', $statements[0]);
    }

    public function testDropTableIfExists(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropIfExists();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop table if exists "users"', $statements[0]);
    }

    public function testDropUnique(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropUnique('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop index "foo"', $statements[0]);
    }

    public function testDropIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dropIndex('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop index "foo"', $statements[0]);
    }

    public function testDropIndexWithSchema(): void {
        $blueprint = new Blueprint(self::grammar(), 'my_schema.users');
        $blueprint->dropIndex('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('drop index "my_schema"."foo"', $statements[0]);
    }

    public function testRenameTable(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->rename('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame('alter table "users" rename to "foo"', $statements[0]);
    }

    public function testAddingPrimaryKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->string('foo')->primary();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table "users" ("foo" varchar not null, primary key ("foo"))',
            $statements[0],
        );
    }

    public function testAddingForeignKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->create();
        $blueprint->string('foo')->primary();
        $blueprint->string('order_id');
        $blueprint->foreign('order_id')->references('id')->on('orders');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table "users" ("foo" varchar not null, "order_id" varchar not null, foreign key("order_id") references "orders"("id"), primary key ("foo"))',
            $statements[0],
        );
    }

    public function testAddingUniqueKey(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->unique('foo', 'bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create unique index "bar" on "users" ("foo")',
            $statements[0],
        );
    }

    public function testAddingIndex(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->index(vec['foo', 'bar'], 'baz');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create index "baz" on "users" ("foo", "bar")',
            $statements[0],
        );
    }

    public function testAddingUniqueKeyWithSchema(): void {
        $blueprint = new Blueprint(self::grammar(), 'foo.users');
        $blueprint->unique('foo', 'bar');

        self::assertSame(
            vec['create unique index "foo"."bar" on "users" ("foo")'],
            self::sql($blueprint),
        );
    }

    public function testAddingIndexWithSchema(): void {
        $blueprint = new Blueprint(self::grammar(), 'foo.users');
        $blueprint->index(vec['foo', 'bar'], 'baz');

        self::assertSame(
            vec['create index "foo"."baz" on "users" ("foo", "bar")'],
            self::sql($blueprint),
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
            'create index "raw_index" on "users" ((function(column)))',
            $statements[0],
        );
    }

    public function testAddingIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->increments('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "id" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingSmallIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallIncrements('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "id" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingMediumIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->mediumIncrements('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "id" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "id" integer primary key autoincrement not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->id('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingBigIncrementingID(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigIncrements('id');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "id" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingString(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo', 100);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->string('foo', 100)->nullable()->default('bar');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar default \'bar\'',
            $statements[0],
        );
    }

    public function testAddingText(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->text('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" text not null',
            $statements[0],
        );
    }

    public function testAddingBigInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->bigInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->integer('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->integer('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingMediumInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->mediumInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->mediumInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingTinyInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->tinyInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->tinyInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingSmallInteger(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallInteger('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer not null',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->smallInteger('foo', true);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" integer primary key autoincrement not null',
            $statements[0],
        );
    }

    public function testAddingFloat(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->float('foo', 5);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" float not null',
            $statements[0],
        );
    }

    public function testAddingDouble(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->double('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" double not null',
            $statements[0],
        );
    }

    public function testAddingDecimal(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->decimal('foo', 5, 2);
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" numeric not null',
            $statements[0],
        );
    }

    public function testAddingBoolean(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->boolean('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" tinyint(1) not null',
            $statements[0],
        );
    }

    public function testAddingDate(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->date('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" date not null',
            $statements[0],
        );
    }

    public function testAddingDateWithDefaultCurrent(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->date('foo')->useCurrent();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" date not null default CURRENT_DATE',
            $statements[0],
        );
    }

    public function testAddingYear(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->year('birth_year');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "birth_year" integer not null',
            $statements[0],
        );
    }

    public function testAddingYearWithDefaultCurrent(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->year('birth_year')->useCurrent();
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "birth_year" integer not null default (CAST(strftime(\'%Y\', \'now\') AS INTEGER))',
            $statements[0],
        );
    }

    public function testAddingDateTime(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingDateTimeWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTime('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingDateTimeTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTimeTz('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingDateTimeTzWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->dateTimeTz('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingTime(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->time('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" time not null',
            $statements[0],
        );
    }

    public function testAddingTimeWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->time('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" time not null',
            $statements[0],
        );
    }

    public function testAddingTimeTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timeTz('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" time not null',
            $statements[0],
        );
    }

    public function testAddingTimeTzWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timeTz('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" time not null',
            $statements[0],
        );
    }

    public function testAddingTimestamp(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingTimestampWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamp('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingTimestampTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampTz('created_at');
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingTimestampTzWithPrecision(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampTz('created_at', 1);
        $statements = self::sql($blueprint);
        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "created_at" datetime not null',
            $statements[0],
        );
    }

    public function testAddingTimestamps(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestamps();
        $statements = self::sql($blueprint);
        self::assertCount(2, $statements);
        self::assertEquals(
            vec[
                'alter table "users" add column "created_at" datetime',
                'alter table "users" add column "updated_at" datetime',
            ],
            $statements,
        );
    }

    public function testAddingTimestampsTz(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->timestampsTz();
        $statements = self::sql($blueprint);
        self::assertCount(2, $statements);
        self::assertEquals(
            vec[
                'alter table "users" add column "created_at" datetime',
                'alter table "users" add column "updated_at" datetime',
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
            'alter table "users" add column "remember_token" varchar',
            $statements[0],
        );
    }

    public function testAddingBinary(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->binary('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" blob not null',
            $statements[0],
        );
    }

    public function testAddingUuid(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->uuid('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar not null',
            $statements[0],
        );
    }

    public function testAddingUuidDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->uuid();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "uuid" varchar not null',
            $statements[0],
        );
    }

    public function testAddingIpAddress(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->ipAddress('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar not null',
            $statements[0],
        );
    }

    public function testAddingIpAddressDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->ipAddress();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "ip_address" varchar not null',
            $statements[0],
        );
    }

    public function testAddingMacAddress(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->macAddress('foo');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "foo" varchar not null',
            $statements[0],
        );
    }

    public function testAddingMacAddressDefaultsColumnName(): void {
        $blueprint = new Blueprint(self::grammar(), 'users');
        $blueprint->macAddress();
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "users" add column "mac_address" varchar not null',
            $statements[0],
        );
    }

    public function testAddingGeometry(): void {
        $blueprint = new Blueprint(self::grammar(), 'geo');
        $blueprint->geometry('coordinates');
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'alter table "geo" add column "coordinates" geometry not null',
            $statements[0],
        );
    }

    public function testAddingGeneratedColumn(): void {
        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->create();
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('"price" - 5')));
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('"price" - 5')));
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table "products" ("price" integer not null, "discounted_virtual" integer as ("price" - 5), "discounted_stored" integer as ("price" - 5) stored)',
            $statements[0],
        );

        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('"price" - 5')))
            ->nullable(false);
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('"price" - 5')))
            ->nullable(false);
        $statements = self::sql($blueprint);

        self::assertCount(3, $statements);
        $expected = vec[
            'alter table "products" add column "price" integer not null',
            'alter table "products" add column "discounted_virtual" integer not null as ("price" - 5)',
            'alter table "products" add column "discounted_stored" integer not null as ("price" - 5) stored',
        ];
        self::assertSame($expected, $statements);
    }

    public function testAddingGeneratedColumnByExpression(): void {
        $blueprint = new Blueprint(self::grammar(), 'products');
        $blueprint->create();
        $blueprint->integer('price');
        $blueprint->integer('discounted_virtual')
            ->virtualAs(new Expression(Sql::raw('"price" - 5')));
        $blueprint->integer('discounted_stored')
            ->storedAs(new Expression(Sql::raw('"price" - 5')));
        $statements = self::sql($blueprint);

        self::assertCount(1, $statements);
        self::assertSame(
            'create table "products" ("price" integer not null, "discounted_virtual" integer as ("price" - 5), "discounted_stored" integer as ("price" - 5) stored)',
            $statements[0],
        );
    }

    public function testDroppingColumnsWorks(): void {
        $blueprint = new Blueprint(self::grammar(), 'users', $table ==> {
            $table->dropColumn('name');
        });

        self::assertEquals(
            vec['alter table "users" drop column "name"'],
            self::sql($blueprint),
        );
    }
}

<<__EntryPoint>>
async function database_sqlite_schema_grammar_test(): Awaitable<void> {
    await (new DatabaseSQLiteSchemaGrammarTest())->run();
}
