namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ComponentMakeCommandTest.php.
 *
 * Blade is not ported: render() returns the view name, and the view is an
 * XHP class in resources/views/<path>.hack. An inline component returns
 * an HtmlString in place of a RawTemplate.
 */
final class ComponentMakeCommandTest extends TestCase {
    public async function testItCanGenerateComponentFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:component', vec['Foo']));

        $this->assertFileContains(
            vec[
                'namespace App\View\Components;',
                'use type Illuminate\View\Component;',
                'final class Foo extends Component',
                "return 'components.foo';",
            ],
            'app/View/Components/Foo.hack',
        );
        $this->assertFilenameExists('resources/views/components/foo.hack');
        $this->assertFilenameNotExists(
            'tests/Feature/View/Components/FooTest.hack',
        );
    }

    public async function testItCanGenerateInlineComponentFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:component', vec['Foo', '--inline']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\View\Components;',
                'use type Illuminate\View\Component;',
                'use type Illuminate\Support\HtmlString;',
                'final class Foo extends Component',
                'public function render(): HtmlString',
            ],
            'app/View/Components/Foo.hack',
        );
        $this->assertFilenameNotExists('resources/views/components/foo.hack');
    }

    public async function testItCanGenerateComponentFileWithTest(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:component', vec['Foo', '--test']),
        );

        $this->assertFilenameExists('app/View/Components/Foo.hack');
        $this->assertFilenameExists('resources/views/components/foo.hack');
        $this->assertFilenameExists(
            'tests/Feature/View/Components/FooTest.hack',
        );
    }

    public async function testItCanGenerateComponentFileWithCustomPath(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:component',
                vec['Foo', '--path=custom/path'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\View\Components;',
                'final class Foo extends Component',
                "return 'custom.path.foo';",
            ],
            'app/View/Components/Foo.hack',
        );
        $this->assertFilenameExists('resources/views/custom/path/foo.hack');
        $this->assertFilenameNotExists(
            'tests/Feature/View/Components/FooTest.hack',
        );
    }

    public async function testItCanGenerateNestedComponentFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:component', vec['Nested/Foo']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\View\Components\Nested;',
                'final class Foo extends Component',
                "return 'components.nested.foo';",
            ],
            'app/View/Components/Nested/Foo.hack',
        );
        $this->assertFilenameExists(
            'resources/views/components/nested/foo.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/View/Components/Nested/FooTest.hack',
        );
    }

    public async function testItCanGenerateNestedComponentFileWithCustomPath(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:component',
                vec['Nested/Foo', '--path=custom/path'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\View\Components\Nested;',
                'final class Foo extends Component',
                "return 'custom.path.foo';",
            ],
            'app/View/Components/Nested/Foo.hack',
        );
        $this->assertFilenameExists('resources/views/custom/path/foo.hack');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_component_make_command_test(
): Awaitable<void> {
    await (new ComponentMakeCommandTest())->run();
}
