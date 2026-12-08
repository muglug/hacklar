namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Console\Migrations\MigrateMakeCommand;
use type Illuminate\Database\Migrations\MigrationCreator;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseMigrationMakeCommandTest.php.
 *
 * The command runs a real creator writing into a temporary directory, with
 * an afterCreate hook recording each (table, path), instead of a creator
 * double. Laravel dumps Composer's autoloader after creating a file; here
 * the hook is where the manifest is refreshed (bin/migration --refresh in
 * example/commands.hack), so testBasicCreateDumpsAutoload checks the hook
 * runs.
 */
final class DatabaseMigrationMakeCommandTest extends TestCase {
    private string $path = '';

    <<__Override>>
    protected function setUp(): void {
        $this->path = \sys_get_temp_dir().
            '/hacklar-migrate-make-'.
            \bin2hex(\random_bytes(6));
    }

    <<__Override>>
    protected function tearDown(): void {
        (new Filesystem())->deleteDirectory($this->path);
    }

    // Runs make:migration and returns the (table, path) the hook saw.
    private async function make(
        vec<string> $arguments,
    ): Awaitable<(?string, string)> {
        $creator = new MigrationCreator(new Filesystem());
        $created = new \HH\Lib\Ref(null);
        $creator->afterCreate(($table, $path) ==> {
            $created->value = tuple($table, $path);
        });
        $artisan = new Artisan();
        (new MigrateMakeCommand($creator, $this->path.'/migrations'))
            ->register($artisan);
        list($code, $output) = await run_artisan(
            $artisan,
            \HH\Lib\Vec\concat(vec['make:migration'], $arguments),
        );
        self::assertSame(0, $code);
        self::assertStringContainsString('created successfully.', $output);
        return $created->value as nonnull;
    }

    private static function assertCreated(
        string $directory,
        string $name,
        string $path,
    ): void {
        self::assertSame($directory, \dirname($path));
        self::assertSame(
            1,
            \preg_match('/^[0-9]{14}_'.$name.'\.hack$/', \basename($path)),
        );
        self::assertFileExists($path);
    }

    public async function testBasicCreateDumpsAutoload(): Awaitable<void> {
        list($_, $path) = await $this->make(vec['create_foo']);
        self::assertFileExists($path);
    }

    public async function testBasicCreateGivesCreatorProperArguments(
    ): Awaitable<void> {
        list($table, $path) = await $this->make(vec['create_foo']);
        self::assertSame('foo', $table);
        self::assertCreated($this->path.'/migrations', 'create_foo', $path);
        self::assertStringContainsString(
            '->create()',
            (new Filesystem())->get($path),
        );
    }

    public async function testBasicCreateGivesCreatorProperArgumentsWhenNameIsStudlyCase(
    ): Awaitable<void> {
        list($table, $path) = await $this->make(vec['CreateFoo']);
        self::assertSame('foo', $table);
        self::assertCreated($this->path.'/migrations', 'create_foo', $path);
    }

    public async function testBasicCreateGivesCreatorProperArgumentsWhenTableIsSet(
    ): Awaitable<void> {
        list($table, $path) =
            await $this->make(vec['create_foo', '--create=users']);
        self::assertSame('users', $table);
        self::assertCreated($this->path.'/migrations', 'create_foo', $path);
        self::assertStringContainsString(
            "'users'",
            (new Filesystem())->get($path),
        );
    }

    public async function testBasicCreateGivesCreatorProperArgumentsWhenCreateTablePatternIsFound(
    ): Awaitable<void> {
        list($table, $path) = await $this->make(vec['create_users_table']);
        self::assertSame('users', $table);
        self::assertCreated(
            $this->path.'/migrations',
            'create_users_table',
            $path,
        );
    }

    public async function testCanSpecifyPathToCreateMigrationsIn(
    ): Awaitable<void> {
        list($_, $path) = await $this->make(
            vec['create_foo', '--path='.$this->path.'/other', '--create=users'],
        );
        self::assertCreated($this->path.'/other', 'create_foo', $path);
    }

    // Added: a change migration uses the update stub.
    public async function testChangeMigrationUsesTheUpdateStub(
    ): Awaitable<void> {
        list($table, $path) =
            await $this->make(vec['add_votes_to_users_table']);
        self::assertSame('users', $table);
        self::assertStringNotContainsString(
            '->create()',
            (new Filesystem())->get($path),
        );
    }
}

<<__EntryPoint>>
async function database_migration_make_command_test(): Awaitable<void> {
    await (new DatabaseMigrationMakeCommandTest())->run();
}
