namespace Hacklar\Test\Laravel\Integration\Console;

use type Hacklar\Test\Laravel\Integration\Generators\TestCase;

/**
 * Port of laravel/framework tests/Integration/Console/GeneratorCommandTest.php.
 *
 * Generated files are .hack files, so FooCommand.php becomes
 * app/Console/Commands/FooCommand.hack, views are resources/views/*.hack
 * and tests tests/Feature/*.hack; the generators chop a .php (or .hack)
 * extension from the name as Laravel's chop .php. The reserved-name
 * message says Hack where Laravel's says PHP, as the reserved names are
 * Hack's keywords and type names. The feature test stub is a plain final
 * class (tests here are not TestCase subclasses), so its check is for
 * "final class SomeTest" rather than "class SomeTest extends TestCase".
 */
final class GeneratorCommandTest extends TestCase {
    public async function testItChopsPhpExtension(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:command', vec['FooCommand.php']),
        );

        $this->assertFilenameExists('app/Console/Commands/FooCommand.hack');

        $this->assertFileContains(
            vec['final class FooCommand extends Command'],
            'app/Console/Commands/FooCommand.hack',
        );
    }

    public async function testItChopsPhpExtensionFromMakeViewCommands(
    ): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:view', vec['foo.php']));

        $this->assertFilenameExists('resources/views/foo/php.hack');
    }

    public async function testItOnlyChopsPhpExtensionFromFilename(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:test', vec['fixtures.php/SomeTest']),
        );

        $this->assertFilenameExists('tests/Feature/fixtures.php/SomeTest.hack');

        $this->assertFileContains(
            vec['final class SomeTest'],
            'tests/Feature/fixtures.php/SomeTest.hack',
        );
    }

    public async function testItCannotGenerateClassUsingReservedName(
    ): Awaitable<void> {
        foreach (
            vec[
                '__halt_compiler',
                '__HALT_COMPILER',
                'array',
                'ARRAY',
                '__class__',
                '__CLASS__',
            ] as $given
        ) {
            self::assertSame(
                0,
                await $this->artisan('make:command', vec[$given]),
            );
            self::assertStringContainsString(
                'The name "'.$given.'" is reserved by Hack.',
                $this->output(),
            );
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_console_generator_command_test(
): Awaitable<void> {
    await (new GeneratorCommandTest())->run();
}
