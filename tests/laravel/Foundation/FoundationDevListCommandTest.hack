namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\{Str, Vec};
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\{DevCommandSource, DevCommands};

/**
 * Port of laravel/framework tests/Foundation/FoundationDevListCommandTest.php.
 *
 * Hack differences:
 * - setUp() resets the registry with DevCommands::flushState() where
 *   Laravel sets its static properties through reflection, which HHVM
 *   forbids.
 * - Options are command-line tokens ('--json', '--filter=server'), and a
 *   pending command runs when its run() is awaited.
 * - getJsonOutput() reads the pending command's output, where Laravel
 *   reads Artisan::call() and Artisan::output().
 * - The expected JSON is built with the command's own key order
 *   (command, name, color, source, priority), as Hack has no
 *   array_merge() of a shape.
 *
 * Left out:
 * - testFormatSourceWithClassAndFunction, testFormatSourceWithFileAndLine,
 *   testFormatSourceWithEmptyArray: they invoke the protected
 *   formatSource() through reflection, and the typechecker rejects
 *   ReflectionMethod::invoke(); DevListCommand is final, so a subclass
 *   cannot expose it. The class@function form is covered through the JSON
 *   output tests.
 */
final class FoundationDevListCommandTest extends ApplicationTestCase {
    <<__Override>>
    protected function setUp(): void {
        DevCommands::flushState();
    }

    <<__Override>>
    protected function tearDown(): void {
        DevCommands::flushState();
    }

    public async function testListsRegisteredCommands(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');
        DevCommands::register('php artisan serve', 'server');

        await $this->artisan('dev:list')
            ->expectsOutputToContain('greeter')
            ->expectsOutputToContain('server')
            ->expectsOutputToContain('Showing [2] dev commands')
            ->assertSuccessful()
            ->run();
    }

    public async function testShowsSingularCommandLabel(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');

        await $this->artisan('dev:list')
            ->expectsOutputToContain('Showing [1] dev command ')
            ->assertSuccessful()
            ->run();
    }

    public async function testJsonOutputContainsAllFields(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');

        await $this->artisan('dev:list', vec['--json'])
            ->assertSuccessful()
            ->run();

        await $this->artisan('dev:list', vec['--json'])
            ->expectsOutput((string)\json_encode(Vec\map(
                DevCommands::commands(),
                $command ==> dict[
                    'command' => $command['command'],
                    'name' => $command['name'],
                    'color' => $command['color'],
                    'source' => self::formatSource($command['source']),
                    'priority' => $command['priority'],
                ],
            )))
            ->assertSuccessful()
            ->run();
    }

    public async function testFilterByName(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');
        DevCommands::register('php artisan serve', 'server');

        await $this->artisan('dev:list', vec['--filter=server', '--json'])
            ->assertSuccessful()
            ->run();
    }

    public async function testFilterByCommand(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');
        DevCommands::register('php artisan serve', 'server');

        await $this->artisan('dev:list', vec['--filter=artisan', '--json'])
            ->assertSuccessful()
            ->run();
    }

    public async function testFilterReturnsFailureWhenNoMatch(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');

        await $this->artisan('dev:list', vec['--filter=nonexistent', '--json'])
            ->assertFailed()
            ->run();
    }

    public async function testEmptyStateWithNoCommands(): Awaitable<void> {
        await $this->artisan('dev:list')
            ->expectsOutputToContain("doesn't have any dev processes")
            ->assertSuccessful()
            ->run();
    }

    public async function testEmptyStateWithFilterReturnsFailure(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');

        await $this->artisan('dev:list', vec['--filter=nonexistent'])
            ->expectsOutputToContain(
                "doesn't have any dev processes matching the given criteria",
            )
            ->assertFailed()
            ->run();
    }

    public async function testExceptVendorExcludesVendorCommands(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'app-cmd');

        await $this->artisan('dev:list', vec['--except-vendor', '--json'])
            ->assertSuccessful()
            ->run();
    }

    public async function testOnlyVendorWithNoVendorCommandsReturnsEmpty(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'app-cmd');

        await $this->artisan('dev:list', vec['--only-vendor', '--json'])
            ->assertFailed()
            ->run();
    }

    public async function testJsonOutputWithFilterContainsOnlyMatchingCommands(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');
        DevCommands::register('php artisan serve', 'server');
        DevCommands::register('php artisan queue:listen', 'queue');

        $output = await $this->getJsonOutput(vec['--filter=artisan']);

        self::assertCount(2, $output);
        self::assertSame('server', idx($output[0], 'name'));
        self::assertSame('queue', idx($output[1], 'name'));
    }

    public async function testJsonOutputIncludesSource(): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');

        $output = await $this->getJsonOutput();

        self::assertArrayHasKey('source', $output[0]);
        self::assertStringContainsString(
            nameof self,
            (string)idx($output[0], 'source'),
        );
    }

    public async function testCombinedFilterAndVendorOptions(
    ): Awaitable<void> {
        DevCommands::register('echo hello', 'greeter');
        DevCommands::register('php artisan serve', 'server');

        $output = await $this->getJsonOutput(
            vec['--filter=server', '--except-vendor'],
        );

        self::assertCount(1, $output);
        self::assertSame('server', idx($output[0], 'name'));
    }

    private async function getJsonOutput(
        vec<string> $options = vec[],
    ): Awaitable<vec<dict<arraykey, mixed>>> {
        $options[] = '--json';

        $command = $this->artisan('dev:list', $options);
        await $command->run();

        $decoded = \json_decode(Str\trim($command->output()), true)
            as KeyedContainer<_, _>;
        $rows = vec[];
        foreach ($decoded as $row) {
            $rows[] = dict($row as KeyedContainer<_, _>);
        }
        return $rows;
    }

    private static function formatSource(DevCommandSource $source): string {
        $class = $source['class'] ?? null;
        $function = $source['function'] ?? null;

        if ($class is string && $class !== '') {
            return $class.'@'.(string)($function as ?string);
        }

        $file = $source['file'] ?? null;
        $line = $source['line'] ?? null;

        return Str\join(
            Vec\filter(
                vec[
                    $file is string ? $file : '',
                    $line is int ? (string)$line : '',
                ],
                $part ==> $part !== '',
            ),
            ':',
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_dev_list_command_test(): Awaitable<void> {
    await (new FoundationDevListCommandTest())->run();
}
