namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ConsoleMakeCommandTest.php.
 *
 * The signature and description are class constants, which register()
 * passes to the console application, in place of the Signature and
 * Description attributes.
 */
final class ConsoleMakeCommandTest extends TestCase {
    public async function testItCanGenerateConsoleFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:command', vec['FooCommand']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Console\Commands;',
                'use type Illuminate\Console\{Application, Command, CommandInput};',
                "const string SIGNATURE = 'app:foo-command';",
                "const string DESCRIPTION = 'Command description';",
                'final class FooCommand extends Command',
            ],
            'app/Console/Commands/FooCommand.hack',
        );
    }

    public async function testItCanGenerateConsoleFileWithCommandOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:command',
                vec['FooCommand', '--command=foo:bar'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Console\Commands;',
                "const string SIGNATURE = 'foo:bar';",
                "const string DESCRIPTION = 'Command description';",
                'final class FooCommand extends Command',
            ],
            'app/Console/Commands/FooCommand.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_console_make_command_test(
): Awaitable<void> {
    await (new ConsoleMakeCommandTest())->run();
}
