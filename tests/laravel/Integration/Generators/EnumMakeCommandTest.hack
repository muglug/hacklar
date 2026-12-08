namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/EnumMakeCommandTest.php.
 *
 * Hack enums always have a base type, so a plain enum is string-backed.
 */
final class EnumMakeCommandTest extends TestCase {
    public async function testItCanGenerateEnumFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:enum', vec['StatusEnum']),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'enum StatusEnum: string',
            ],
            'app/StatusEnum.hack',
        );
    }

    public async function testItCanGenerateEnumFileWithString(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:enum', vec['StringEnum', '--string']),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'enum StringEnum: string',
            ],
            'app/StringEnum.hack',
        );
    }

    public async function testItCanGenerateEnumFileWithInt(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:enum', vec['IntEnum', '--int']),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'enum IntEnum: int',
            ],
            'app/IntEnum.hack',
        );
    }

    public async function testItCanGenerateEnumFileInEnumsFolder(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Enums'));

        self::assertSame(
            0,
            await $this->artisan('make:enum', vec['OrderStatusEnum']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Enums;',
                'enum OrderStatusEnum',
            ],
            'app/Enums/OrderStatusEnum.hack',
        );
    }

    public async function testItCanGenerateEnumFileInEnumerationsFolder(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Enumerations'));

        self::assertSame(
            0,
            await $this->artisan('make:enum', vec['OrderStatusEnum']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Enumerations;',
                'enum OrderStatusEnum',
            ],
            'app/Enumerations/OrderStatusEnum.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_enum_make_command_test(
): Awaitable<void> {
    await (new EnumMakeCommandTest())->run();
}
