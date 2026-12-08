namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\{
    Application,
    DevCommand,
    DevCommandArray,
    DevCommandColor,
    DevCommands,
};

/**
 * Port of laravel/framework tests/Foundation/FoundationDevCommandsTest.php.
 *
 * Hack differences:
 * - setUp() resets the registry with DevCommands::flushState() where
 *   Laravel sets each static property through reflection. HHVM forbids
 *   setting static properties through reflection in RepoAuthoritative
 *   mode, so the tests that seed $commands register them instead: default
 *   commands through registerDefaults() and userland ones through
 *   register(). A vendor-priority command needs every frame of the
 *   registering stack to be under the base path's vendor directory, which
 *   a test cannot arrange, so the without*Commands tests check only the
 *   default and local commands.
 * - artisan() prefixes the command with this project's Artisan command
 *   line (Console\Application::formatCommandString()), where Laravel
 *   writes "php artisan".
 * - Colors are DevCommandColor values, which are strings.
 *
 * Left out:
 * - testResolvePriorityDetectsUserlandThroughDevCommandsFrame,
 *   testResolvePriorityDetectsVendor,
 *   testResolvePriorityDetectsUserlandCallingVendorHelper: they invoke the
 *   protected resolvePriority() through reflection, and the typechecker
 *   rejects ReflectionMethod::invoke() (deprecated, error 4128, which
 *   cannot be suppressed). Userland and default priorities are covered
 *   through register() and registerDefaults().
 * - testUserlandOverwritesVendorPriority,
 *   testDefaultDoesNotOverwriteVendorPriority,
 *   testVendorCommandsAreIncludedByDefault: they seed a vendor-priority
 *   command through reflection (see above).
 * - testRegisterDefaultsRegistersExpectedCommands: it expects the Pail
 *   "logs" process, and Pail is not ported, so registerDefaults() never
 *   adds it (testRegisterDefaultsExcludesPailWhenNotInstalled covers the
 *   other three).
 * - testRegisterDefaultsExcludesPailOnWindows: Windows only, and it mocks
 *   the File facade.
 */
final class FoundationDevCommandsTest extends TestCase {
    private ?string $temporaryBasePath = null;

    <<__Override>>
    protected function setUp(): void {
        DevCommands::flushState();
        new Application(__DIR__);
    }

    <<__Override>>
    protected function tearDown(): void {
        $path = $this->temporaryBasePath;
        if ($path is nonnull) {
            (new Filesystem())->deleteDirectory($path);
            $this->temporaryBasePath = null;
        }
        DevCommands::flushState();
        Container::setInstance(null);
    }

    private static function app(): Application {
        return Container::getInstance()->get<Application>();
    }

    // Point the application at an isolated base path so package.json is
    // never touched in the repository.
    private function useTemporaryBasePath(bool $withPackageJson): void {
        $path = \sys_get_temp_dir().'/dev_commands_test_'.\uniqid();
        \mkdir($path);
        if ($withPackageJson) \touch($path.'/package.json');
        $this->temporaryBasePath = $path;
        self::app()->setBasePath($path);
    }

    private static function names(vec<DevCommandArray> $commands): vec<string> {
        return Vec\map($commands, $command ==> $command['name']);
    }

    private static function named(
        vec<DevCommandArray> $commands,
        string $name,
    ): DevCommandArray {
        return C\findx($commands, $command ==> $command['name'] === $name);
    }

    public function testRegisterAddsCommand(): void {
        $devCommand = DevCommands::register('echo hello', 'greeter');

        self::assertInstanceOf(DevCommand::class, $devCommand);

        $commands = DevCommands::commands();

        self::assertCount(1, $commands);
        self::assertSame('echo hello', $commands[0]['command']);
        self::assertSame('greeter', $commands[0]['name']);
    }

    public function testRegisterDerivesNameFromCommand(): void {
        DevCommands::register('echo hello world');

        $commands = DevCommands::commands();

        self::assertSame('echo', $commands[0]['name']);
    }

    public function testArtisanPrefixesCommand(): void {
        DevCommands::artisan('serve --host=localhost', 'server');

        $commands = DevCommands::commands();

        self::assertSame(
            \Illuminate\Console\Application::formatCommandString(
                'serve --host=localhost',
            ),
            $commands[0]['command'],
        );
        self::assertSame('server', $commands[0]['name']);
    }

    public function testArtisanDerivesNameFromCommand(): void {
        DevCommands::artisan('queue:listen --tries=1');

        $commands = DevCommands::commands();

        self::assertSame('queue:listen', $commands[0]['name']);
    }

    public function testExceptExcludesCommands(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');
        DevCommands::register('echo three', 'three');

        DevCommands::except('two');

        $commands = DevCommands::commands();

        self::assertCount(2, $commands);
        self::assertSame('one', $commands[0]['name']);
        self::assertSame('three', $commands[1]['name']);
    }

    public function testOnlyIncludesOnlySpecifiedCommands(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');
        DevCommands::register('echo three', 'three');

        DevCommands::only('one', 'three');

        $commands = DevCommands::commands();

        self::assertCount(2, $commands);
        self::assertSame('one', $commands[0]['name']);
        self::assertSame('three', $commands[1]['name']);
    }

    public function testOnlyTakesPrecedenceOverExcept(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');
        DevCommands::register('echo three', 'three');

        DevCommands::only('one', 'two');
        DevCommands::except('two');

        $commands = DevCommands::commands();

        self::assertCount(1, $commands);
        self::assertSame('one', $commands[0]['name']);
    }

    public function testOrderSortsCommands(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');
        DevCommands::register('echo three', 'three');

        DevCommands::order(vec['three', 'one', 'two']);

        self::assertSame(
            vec['three', 'one', 'two'],
            self::names(DevCommands::commands()),
        );
    }

    public function testOrderLeavesUnnamedCommandsInRegistrationOrder(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');
        DevCommands::register('echo three', 'three');
        DevCommands::register('echo four', 'four');

        DevCommands::order(vec['four']);

        self::assertSame(
            vec['four', 'one', 'two', 'three'],
            self::names(DevCommands::commands()),
        );
    }

    public function testCommandsGetAutoAssignedColors(): void {
        DevCommands::register('echo one', 'one');
        DevCommands::register('echo two', 'two');

        $commands = DevCommands::commands();

        self::assertNotNull($commands[0]['color']);
        self::assertNotNull($commands[1]['color']);
        self::assertNotSame($commands[0]['color'], $commands[1]['color']);
    }

    public function testExplicitColorIsPreserved(): void {
        DevCommands::register('echo one', 'one')->pink();
        DevCommands::register('echo two', 'two');

        $commands = DevCommands::commands();

        self::assertSame(DevCommandColor::PINK, $commands[0]['color']);
        self::assertNotSame(DevCommandColor::PINK, $commands[1]['color']);
    }

    public function testAutoColorSkipsExplicitlyUsedColors(): void {
        DevCommands::register('echo one', 'one')->blue();
        DevCommands::register('echo two', 'two');

        $commands = DevCommands::commands();

        self::assertSame(DevCommandColor::BLUE, $commands[0]['color']);
        self::assertNotSame(DevCommandColor::BLUE, $commands[1]['color']);
    }

    public function testColorsRecycleWhenAllUsed(): void {
        DevCommands::register('cmd1', 'c1');
        DevCommands::register('cmd2', 'c2');
        DevCommands::register('cmd3', 'c3');
        DevCommands::register('cmd4', 'c4');
        DevCommands::register('cmd5', 'c5');
        DevCommands::register('cmd6', 'c6');
        DevCommands::register('cmd7', 'c7');

        $commands = DevCommands::commands();

        self::assertCount(7, $commands);

        foreach ($commands as $command) {
            self::assertNotNull($command['color']);
        }
    }

    public function testRegisteringCommandWithSameNameAndSamePriorityOverwritesPrevious(
    ): void {
        DevCommands::register('echo old', 'myname');
        DevCommands::register('echo new', 'myname');

        $commands = DevCommands::commands();

        self::assertCount(1, $commands);
        self::assertSame('echo new', $commands[0]['command']);
    }

    public function testUserlandOverwritesDefaultPriority(): void {
        // registerDefaults() gets DEFAULT priority, then register() gets
        // USERLAND.
        DevCommands::registerDefaults();
        DevCommands::register('custom-server', 'server');

        $server = self::named(DevCommands::commands(), 'server');
        self::assertSame('custom-server', $server['command']);
        self::assertSame(DevCommand::PRIORITY_USERLAND, $server['priority']);
    }

    public function testDefaultDoesNotOverwriteUserlandPriority(): void {
        DevCommands::register('userland-server', 'server');

        // registerDefaults() gets DEFAULT priority — should NOT overwrite
        // userland.
        DevCommands::registerDefaults();

        self::assertSame(
            'userland-server',
            self::named(DevCommands::commands(), 'server')['command'],
        );
    }

    public function testDefaultPriorityIsLowest(): void {
        DevCommands::registerDefaults();

        $serverCommand = self::named(DevCommands::commands(), 'server');

        self::assertSame(
            DevCommand::PRIORITY_DEFAULT,
            $serverCommand['priority'],
        );
    }

    public function testUserlandRegistrationGetsUserlandPriority(): void {
        DevCommands::register('echo hello', 'greeter');

        $commands = DevCommands::commands();

        self::assertSame(
            DevCommand::PRIORITY_USERLAND,
            $commands[0]['priority'],
        );
    }

    public function testRegisterDefaultsExcludesPailWhenNotInstalled(): void {
        $this->useTemporaryBasePath(true);

        DevCommands::registerDefaults();

        $commands = DevCommands::commands();

        self::assertCount(3, $commands);

        $names = self::names($commands);
        self::assertContains('server', $names);
        self::assertContains('queue', $names);
        self::assertContains('vite', $names);
        self::assertNotContains('logs', $names);
    }

    public function testRegisterDefaultsExcludesViteWithoutPackageJson(): void {
        $this->useTemporaryBasePath(false);

        DevCommands::registerDefaults();

        $names = self::names(DevCommands::commands());

        self::assertContains('server', $names);
        self::assertContains('queue', $names);
        self::assertNotContains('vite', $names);
    }

    public function testRegisteredCommandIncludesSource(): void {
        DevCommands::register('echo hello', 'greeter');

        $commands = DevCommands::commands();

        self::assertSame(self::class, $commands[0]['source']['class'] ?? null);
    }

    public function testWithoutVendorCommandsExcludesOnlyVendorCommands(
    ): void {
        DevCommands::registerDefaults();
        DevCommands::register('echo local', 'local');

        DevCommands::withoutVendorCommands();

        $names = self::names(DevCommands::commands());

        self::assertContains('server', $names);
        self::assertContains('local', $names);
    }

    public function testWithoutDefaultCommandsExcludesOnlyFrameworkDefaultCommands(
    ): void {
        DevCommands::registerDefaults();
        DevCommands::register('echo local', 'local');

        DevCommands::withoutDefaultCommands();

        $names = self::names(DevCommands::commands());

        self::assertNotContains('server', $names);
        self::assertContains('local', $names);
    }

    public function testWithoutVendorAndDefaultCommandsKeepsOnlyLocalCommands(
    ): void {
        DevCommands::registerDefaults();
        DevCommands::register('echo local', 'local');

        DevCommands::withoutVendorCommands();
        DevCommands::withoutDefaultCommands();

        self::assertSame(vec['local'], self::names(DevCommands::commands()));
    }
}

<<__EntryPoint>>
async function laravel_foundation_dev_commands_test(): Awaitable<void> {
    await (new FoundationDevCommandsTest())->run();
}
