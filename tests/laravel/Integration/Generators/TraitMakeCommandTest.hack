namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/TraitMakeCommandTest.php.
 */
final class TraitMakeCommandTest extends TestCase {
    public async function testItCanGenerateTraitFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:trait', vec['FooTrait']),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'trait FooTrait',
            ],
            'app/FooTrait.hack',
        );
    }

    public async function testItCanGenerateTraitFileWhenTraitsFolderExists(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Traits'));

        self::assertSame(
            0,
            await $this->artisan('make:trait', vec['FooTrait']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Traits;',
                'trait FooTrait',
            ],
            'app/Traits/FooTrait.hack',
        );
    }

    public async function testItCanGenerateTraitFileWhenConcernsFolderExists(
    ): Awaitable<void> {
        $this->files->ensureDirectoryExists($this->appPath('Concerns'));

        self::assertSame(
            0,
            await $this->artisan('make:trait', vec['FooTrait']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Concerns;',
                'trait FooTrait',
            ],
            'app/Concerns/FooTrait.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_trait_make_command_test(
): Awaitable<void> {
    await (new TraitMakeCommandTest())->run();
}
