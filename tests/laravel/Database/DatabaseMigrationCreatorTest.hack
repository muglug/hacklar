namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Database/DatabaseMigrationCreatorTest.php.
 *
 * The creator writes into a temporary directory with a real Filesystem
 * instead of a Filesystem double and a mocked getDatePrefix(), so the
 * tests check the files written. Migration files are .hack, and their IDs
 * take a YmdHis prefix. A duplicate is a file of the same name in the
 * directory, not a loaded class.
 *
 * Left out:
 * - testOverriddenDatePrefixRetainsExistingBehavior and
 *   testOverriddenCreateMethodRetainsExistingDatePrefixBehavior: the
 *   creator is final.
 */
final class DatabaseMigrationCreatorTest extends TestCase {
    private string $path = '';

    <<__Override>>
    protected function setUp(): void {
        $this->path = \sys_get_temp_dir().
            '/hacklar-migration-creator-'.
            \bin2hex(\random_bytes(6));
        $files = new Filesystem();
        $files->ensureDirectoryExists($this->path.'/stubs');
        $files->put($this->path.'/stubs/migration.stub', 'return new class');
        $files->put(
            $this->path.'/stubs/migration.update.stub',
            'return new class DummyTable',
        );
        $files->put(
            $this->path.'/stubs/migration.create.stub',
            'return new class {{ table }}',
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        (new Filesystem())->deleteDirectory($this->path);
    }

    private function creator(): MigrationCreator {
        return new MigrationCreator(new Filesystem(), $this->path.'/stubs');
    }

    private function assertCreated(string $file, string $contents): void {
        self::assertSame(
            1,
            \preg_match(
                '/^'.
                \preg_quote($this->path, '/').
                '\/[0-9]{14}_create_bar\.hack$/',
                $file,
            ),
        );
        self::assertSame($contents, (new Filesystem())->get($file));
    }

    public function testBasicCreateMethodStoresMigrationFile(): void {
        $file = $this->creator()->create('create_bar', $this->path);
        $this->assertCreated($file, 'return new class');
    }

    public function testBasicCreateMethodCallsPostCreateHooks(): void {
        $creator = $this->creator();
        $hooked = new \HH\Lib\Ref(null);
        $creator->afterCreate(($table, $path) ==> {
            $hooked->value = tuple($table, $path);
        });

        $file = $creator->create('create_bar', $this->path, 'baz');

        $this->assertCreated($file, 'return new class baz');
        self::assertEquals(tuple('baz', $file), $hooked->value);
    }

    public function testTableUpdateMigrationStoresMigrationFile(): void {
        $file = $this->creator()->create('create_bar', $this->path, 'baz');
        $this->assertCreated($file, 'return new class baz');
    }

    public function testTableCreationMigrationStoresMigrationFile(): void {
        $file =
            $this->creator()->create('create_bar', $this->path, 'baz', true);
        $this->assertCreated($file, 'return new class baz');
    }

    public function testTableUpdateMigrationWontCreateDuplicateClass(): void {
        $creator = $this->creator();
        $creator->create('migration_creator_fake_migration', $this->path);
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $creator->create(
                'migration_creator_fake_migration',
                $this->path,
            ),
            'A MigrationCreatorFakeMigration migration already exists.',
        );
    }

    public function testMigrationsCreatedWithinTheSameSecondHaveIncreasingDatePrefixes(
    ): void {
        $creator = $this->creator();
        $first = $creator->create('create_bs_table', $this->path, 'bs', true);
        $second = $creator->create('create_as_table', $this->path, 'as', true);
        // Compare as times: one second past :59 rolls the minute over.
        $time = (string $file) ==> {
            $date = \DateTimeImmutable::createFromFormat(
                'YmdHis',
                Str\slice(\basename($file), 0, 14),
            );
            return $date is \DateTimeImmutable ? $date->getTimestamp() : null;
        };
        self::assertSame(($time($first) ?? 0) + 1, $time($second));
    }

    // Added: the default stubs define the up and down functions the
    // manifest generator looks for.
    public function testDefaultStubsDefineUpAndDownFunctions(): void {
        $file = (new MigrationCreator(new Filesystem()))
            ->create('create_flights_table', $this->path, 'flights', true);
        $id = \basename($file, '.hack');
        $contents = (new Filesystem())->get($file);
        self::assertStringContainsString('function m_'.$id.'(', $contents);
        self::assertStringContainsString('function m_'.$id.'_down(', $contents);
        self::assertStringContainsString("'flights'", $contents);
    }
}

<<__EntryPoint>>
async function database_migration_creator_test(): Awaitable<void> {
    await (new DatabaseMigrationCreatorTest())->run();
}
