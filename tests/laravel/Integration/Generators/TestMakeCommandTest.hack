namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/TestMakeCommandTest.php.
 *
 * Hack tests are plain classes with test_* methods, so the stubs have no
 * PHPUnit, RefreshDatabase or WithFaker imports.
 * Left out: the --pest cases, as Pest is not available.
 *
 * Left out by name:
 * - The --pest cases (Pest is not available):
 *   testItCanGenerateFeatureTestUsingPest,
 *   testItCanGenerateUnitTestUsingPest.
 */
final class TestMakeCommandTest extends TestCase {
    public async function testItCanGenerateFeatureTest(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:test', vec['FooTest']));

        $this->assertFileContains(
            vec[
                'namespace Tests\Feature;',
                'final class FooTest',
                'public async function test_example(): Awaitable<void>',
            ],
            'tests/Feature/FooTest.hack',
        );
    }

    public async function testItCanGenerateUnitTest(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:test', vec['FooTest', '--unit']),
        );

        $this->assertFileContains(
            vec[
                'namespace Tests\Unit;',
                'final class FooTest',
                'public function test_example(): void',
            ],
            'tests/Unit/FooTest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_test_make_command_test(
): Awaitable<void> {
    await (new TestMakeCommandTest())->run();
}
