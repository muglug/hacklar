namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/InterfaceMakeCommandTest.php.
 */
final class InterfaceMakeCommandTest extends TestCase {
    public async function testItCanGenerateInterfaceFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:interface', vec['Gateway']),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'interface Gateway',
            ],
            'app/Gateway.hack',
        );
    }

    public async function testItCanGenerateInterfaceFileWhenContractsFolderExists(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Contracts'));

        self::assertSame(
            0,
            await $this->artisan('make:interface', vec['Gateway']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Contracts;',
                'interface Gateway',
            ],
            'app/Contracts/Gateway.hack',
        );
    }

    public async function testItCanGenerateInterfaceFileWhenInterfacesFolderExists(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Interfaces'));

        self::assertSame(
            0,
            await $this->artisan('make:interface', vec['Gateway']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Interfaces;',
                'interface Gateway',
            ],
            'app/Interfaces/Gateway.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_interface_make_command_test(
): Awaitable<void> {
    await (new InterfaceMakeCommandTest())->run();
}
