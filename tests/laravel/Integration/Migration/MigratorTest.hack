namespace Hacklar\Test\Laravel\Integration\Migration;

use namespace HH\Lib\IO;
use type Hacklar\{Dialect, Sql};
use type Illuminate\Console\OutputStyle;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\{DatabaseMigrationRepository, Migrator};
use type Illuminate\Database\Schema\Blueprint;
use type Illuminate\Database\Schema\Grammars\Grammar;
use function Hacklar\Test\Laravel\Database\{fixture_create, fixture_drop};

/**
 * Port of laravel/framework tests/Integration/Migration/MigratorTest.php.
 *
 * The Fixtures directory is a manifest of migration records over an
 * in-memory SQLite database, each built with a Blueprint as the fixture
 * classes build them through the Schema facade; Laravel's shouldRun() is
 * the add_age_to_people record's 'should_run' check. run([path]) is
 * runPending($fixtures), and the migrator writes to a scripted OutputStyle
 * where Laravel uses a BufferedOutput. shouldSkip() takes the migration
 * record where Laravel takes its path. A pretended migration is named by
 * its ID, as the manifest has no class names (Laravel prints
 * CreatePeopleTable and ModifyPeopleTable for the named classes), and
 * the SQLite grammar quotes identifiers with backticks where Laravel's
 * uses double quotes. withoutMigrations() strips the .hack extension of a
 * migration file name, as Laravel strips .php.
 *
 * Left out:
 * - testIgnorePretendModeForCallbackData,
 *   testIgnorePretendModeForCallbackOutputDynamicContentIsShown and
 *   testIgnorePretendModeForCallbackOutputDynamicContentNotShown: a
 *   manifest migration is a list of statements, not code that runs
 *   queries under DB::withoutPretending() while it is pretended.
 */
final class MigratorTest extends \Hacklar\Test\Laravel\TestCase {
    private ?Connection $db = null;
    private ?Migrator $subject = null;
    private ?IO\MemoryHandle $output = null;
    private vec<string> $expectedLines = vec[];

    // Laravel's setUp(): a fresh database, migrator and ledger.
    private async function boot(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $this->db = $db;
        $this->subject = $this->newMigrator(true);
        await $this->subject()->getRepository()->createRepository();
    }

    <<__Override>>
    protected function tearDown(): void {
        Migrator::withoutMigrations(vec[]);
    }

    private function newMigrator(bool $withOutput): Migrator {
        $db = $this->db as nonnull;
        $migrator = new Migrator(new DatabaseMigrationRepository($db), $db);
        if ($withOutput) {
            $output = new IO\MemoryHandle();
            $this->output = $output;
            $migrator->setOutput(OutputStyle::scripted(
                new IO\MemoryHandle(),
                $output,
                new IO\MemoryHandle(),
                false,
            ));
        }
        return $migrator;
    }

    private function subject(): Migrator {
        return $this->subject as nonnull;
    }

    private static function alter(
        (function(Blueprint): void) $callback,
    ): vec<Sql> {
        $blueprint =
            new Blueprint(Grammar::for(Dialect::SQLITE), 'people', $callback);
        return $blueprint->toSql();
    }

    private static function fixtures(): vec<\HackCompat\Migration> {
        return vec[
            shape(
                'id' => '2014_10_12_000000_create_people_table',
                'statements' => fixture_create('people', $table ==> {
                    $table->increments('id');
                    $table->string('name');
                    $table->string('email')->unique();
                    $table->string('password');
                    $table->rememberToken();
                    $table->timestamps();
                }),
                'down' => fixture_drop('people'),
            ),
            shape(
                'id' => '2015_10_04_000000_modify_people_table',
                'statements' => self::alter(
                    $table ==> {
                        $table->string('first_name')->nullable();
                    },
                ),
                'down' => self::alter(
                    $table ==> {
                        $table->dropColumn('first_name');
                    },
                ),
            ),
            shape(
                'id' => '2016_10_04_000000_modify_people_table',
                'statements' => self::alter(
                    $table ==> {
                        $table->string('last_name')->nullable();
                    },
                ),
                'down' => self::alter(
                    $table ==> {
                        $table->dropColumn('last_name');
                    },
                ),
            ),
            shape(
                'id' => '2017_10_04_000000_add_age_to_people',
                'statements' => self::alter(
                    $table ==> {
                        $table->unsignedInteger('age')->nullable();
                    },
                ),
                'down' => self::alter(
                    $table ==> {
                        $table->dropColumn('age');
                    },
                ),
                'should_run' => () ==> false,
            ),
        ];
    }

    private async function hasTable(string $table): Awaitable<bool> {
        return await ($this->db as nonnull)->getSchemaBuilder()
            ->hasTable($table);
    }

    private async function hasColumn(
        string $table,
        string $column,
    ): Awaitable<bool> {
        return await ($this->db as nonnull)->getSchemaBuilder()
            ->hasColumn($table, $column);
    }

    public async function testMigrate(): Awaitable<void> {
        await $this->boot();
        $this->expectInfo('Running migrations.');

        $this->expectTask('2014_10_12_000000_create_people_table', 'DONE');
        $this->expectTask('2015_10_04_000000_modify_people_table', 'DONE');
        $this->expectTask('2016_10_04_000000_modify_people_table', 'DONE');
        $this->expectTask('2017_10_04_000000_add_age_to_people', 'SKIPPED');

        await $this->subject()->runPending(self::fixtures());
        $this->assertExpectedOutput();

        self::assertTrue(await $this->hasTable('people'));
        self::assertTrue(await $this->hasColumn('people', 'first_name'));
        self::assertTrue(await $this->hasColumn('people', 'last_name'));
        self::assertFalse(await $this->hasColumn('people', 'age'));
    }

    public async function testMigrateWithoutOutput(): Awaitable<void> {
        await $this->boot();
        $this->subject = $this->newMigrator(false);

        await $this->subject()->runPending(self::fixtures());

        self::assertTrue(await $this->hasTable('people'));
        self::assertTrue(await $this->hasColumn('people', 'first_name'));
        self::assertTrue(await $this->hasColumn('people', 'last_name'));
        self::assertFalse(await $this->hasColumn('people', 'age'));
    }

    public async function testWithSkippedMigrations(): Awaitable<void> {
        await $this->boot();
        $this->subject = $this->newMigrator(true);

        Migrator::withoutMigrations(vec[
            '2015_10_04_000000_modify_people_table.hack',
            '2016_10_04_000000_modify_people_table',
        ]);

        await $this->subject()->runPending(self::fixtures());
        $this->assertExpectedOutput();
        self::assertTrue(await $this->hasTable('people'));
        self::assertFalse(await $this->hasColumn('people', 'first_name'));
        self::assertFalse(await $this->hasColumn('people', 'last_name'));

        Migrator::withoutMigrations(vec[]);
        await $this->subject()->runPending(self::fixtures());
        self::assertTrue(await $this->hasColumn('people', 'first_name'));
        self::assertTrue(await $this->hasColumn('people', 'last_name'));
    }

    public async function testShouldSkip(): Awaitable<void> {
        await $this->boot();
        $fixtures = self::fixtures();
        self::assertFalse($this->subject()->shouldSkip($fixtures[0]));
        self::assertTrue($this->subject()->shouldSkip($fixtures[3]));
    }

    public async function testRollback(): Awaitable<void> {
        await $this->boot();
        await ($this->db as nonnull)->statement(Sql::raw(
            'CREATE TABLE people(id INT, first_name VARCHAR, last_name VARCHAR);',
        ));
        $repository = $this->subject()->getRepository();
        await $repository->log('2014_10_12_000000_create_people_table', 1);
        await $repository->log('2015_10_04_000000_modify_people_table', 1);
        await $repository->log('2016_10_04_000000_modify_people_table', 1);

        $this->expectInfo('Rolling back migrations.');

        $this->expectTask('2016_10_04_000000_modify_people_table', 'DONE');
        $this->expectTask('2015_10_04_000000_modify_people_table', 'DONE');
        $this->expectTask('2014_10_12_000000_create_people_table', 'DONE');

        await $this->subject()->rollback(self::fixtures());
        $this->assertExpectedOutput();

        self::assertFalse(await $this->hasTable('people'));
    }

    public async function testPretendMigrate(): Awaitable<void> {
        await $this->boot();
        $this->expectInfo('Running migrations.');

        $this->expectTwoColumnDetail('2014_10_12_000000_create_people_table');
        $this->expectBulletList(vec[
            'create table `people` (`id` integer primary key autoincrement not null, `name` varchar not null, `email` varchar not null, `password` varchar not null, `remember_token` varchar, `created_at` datetime, `updated_at` datetime)',
            'create unique index `people_email_unique` on `people` (`email`)',
        ]);

        $this->expectTwoColumnDetail('2015_10_04_000000_modify_people_table');
        $this->expectBulletList(vec[
            'alter table `people` add column `first_name` varchar',
        ]);

        $this->expectTwoColumnDetail('2016_10_04_000000_modify_people_table');
        $this->expectBulletList(vec[
            'alter table `people` add column `last_name` varchar',
        ]);

        await $this->subject()
            ->runPending(self::fixtures(), shape('pretend' => true));
        $this->assertExpectedOutput();

        self::assertFalse(await $this->hasTable('people'));
    }

    private function expectInfo(string $message): void {
        $this->expectedLines[] = $message;
    }

    private function expectTwoColumnDetail(string $first): void {
        $this->expectedLines[] = $first;
    }

    private function expectBulletList(vec<string> $elements): void {
        foreach ($elements as $element)
            $this->expectedLines[] = '⇂ '.$element;
    }

    private function expectTask(string $description, string $result): void {
        $this->expectedLines[] = $description;
        $this->expectedLines[] = $result;
    }

    private function assertExpectedOutput(): void {
        $output = $this->output?->getBuffer() ?? '';
        foreach ($this->expectedLines as $expected)
            self::assertStringContainsString($expected, $output);
        $this->expectedLines = vec[];
    }
}

<<__EntryPoint>>
async function laravel_integration_migration_migrator_test(): Awaitable<void> {
    await (new MigratorTest())->run();
}
