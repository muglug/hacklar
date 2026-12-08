namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ViewMakeCommandTest.php.
 *
 * Blade is not ported: a view is an XHP class in resources/views/<path>.hack,
 * and its test renders it through the XHP engine.
 */
final class ViewMakeCommandTest extends TestCase {
    public async function testItCanGenerateViewFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:view', vec['foo']));

        $this->assertFileContains(
            vec[
                'namespace App\Views;',
                'final xhp class foo extends Core\element',
            ],
            'resources/views/foo.hack',
        );
        $this->assertFilenameNotExists('tests/Feature/View/FooTest.hack');
    }

    public async function testItCanGenerateViewFileWithTest(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:view', vec['foo', '--test']),
        );

        $this->assertFilenameExists('resources/views/foo.hack');
        $this->assertFilenameExists('tests/Feature/View/FooTest.hack');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_view_make_command_test(
): Awaitable<void> {
    await (new ViewMakeCommandTest())->run();
}
