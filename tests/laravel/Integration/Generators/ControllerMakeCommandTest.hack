namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ControllerMakeCommandTest.php.
 *
 * Generated controllers extend Illuminate\Routing\Controller when the
 * application has no base controller (Laravel drops "extends Controller"),
 * and actions take the request and return Awaitable<Response>, so the
 * method assertions check the Hack signatures; model stubs read the bound
 * model from the request's route instead of taking it as an argument.
 * Invokable controllers implement Hacklar\InvokableController's invoke().
 * Laravel's prompt to generate a missing model is left out, so its
 * expectsQuestion() calls are dropped.
 */
final class ControllerMakeCommandTest extends TestCase {
    const string INDEX =
        'public async function index(Request $request): Awaitable<Response>';
    const string CREATE =
        'public async function create(Request $request): Awaitable<Response>';
    const string STORE =
        'public async function store(Request $request): Awaitable<Response>';
    const string SHOW =
        'public async function show(Request $request): Awaitable<Response>';
    const string EDIT =
        'public async function edit(Request $request): Awaitable<Response>';
    const string UPDATE =
        'public async function update(Request $request): Awaitable<Response>';
    const string DESTROY =
        'public async function destroy(Request $request): Awaitable<Response>';
    const string INVOKE =
        'public async function invoke(Request $request): Awaitable<Response>';

    public async function testItCanGenerateControllerFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:controller', vec['FooController']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'use type Illuminate\Routing\Controller;',
                'final class FooController extends Controller',
            ],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFileNotContains(
            vec['App\Http\Controllers\Controller', self::INVOKE],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/Http/Controllers/FooControllerTest.hack',
        );
    }

    public async function testItCanGenerateControllerFileWhenBaseControllerExists(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:controller', vec['Controller']),
        );
        self::assertSame(
            0,
            await $this->artisan('make:controller', vec['FooController']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'abstract class Controller extends \Illuminate\Routing\Controller',
            ],
            'app/Http/Controllers/Controller.hack',
        );
        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'final class FooController extends Controller',
            ],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFileNotContains(
            vec['use type Illuminate\Routing\Controller;'],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/Http/Controllers/FooControllerTest.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithInvokableTypeOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--type=invokable'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'final class FooController',
                self::INVOKE,
            ],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithInvokableOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--invokable'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'final class FooController extends Controller implements InvokableController',
                self::INVOKE,
            ],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithModelOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--model=Foo'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type App\Models\Foo;',
                self::INDEX,
                self::CREATE,
                self::STORE,
                self::SHOW,
                self::EDIT,
                self::UPDATE,
                self::DESTROY,
                '$foo = $request->route()?->parameter(\'foo\') as Foo;',
            ],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithModelAndParentOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--model=Bar', '--parent=Foo'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                "use type App\Models\Bar;\nuse type App\Models\Foo;",
                self::INDEX,
                self::CREATE,
                self::STORE,
                self::SHOW,
                self::EDIT,
                self::UPDATE,
                self::DESTROY,
                '$foo = $request->route()?->parameter(\'foo\') as Foo;',
                '$bar = $request->route()?->parameter(\'bar\') as Bar;',
            ],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithApiOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--api'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'final class FooController',
                self::INDEX,
                self::STORE,
                self::UPDATE,
                self::DESTROY,
            ],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFileNotContains(
            vec[self::CREATE, self::EDIT],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithInvokableIgnoresApiOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--api', '--invokable'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type Illuminate\Http\{Request, Response};',
                'final class FooController',
                self::INVOKE,
            ],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFileNotContains(
            vec[self::INDEX, self::STORE, self::UPDATE, self::DESTROY],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithApiAndModelOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--model=Foo', '--api'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Controllers;',
                'use type App\Models\Foo;',
                self::INDEX,
                self::STORE,
                self::SHOW,
                self::UPDATE,
                self::DESTROY,
            ],
            'app/Http/Controllers/FooController.hack',
        );
        $this->assertFileNotContains(
            vec[self::CREATE, self::EDIT],
            'app/Http/Controllers/FooController.hack',
        );
    }

    public async function testItCanGenerateControllerFileWithTest(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:controller',
                vec['FooController', '--test'],
            ),
        );

        $this->assertFilenameExists('app/Http/Controllers/FooController.hack');
        $this->assertFilenameExists(
            'tests/Feature/Http/Controllers/FooControllerTest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_controller_make_command_test(
): Awaitable<void> {
    await (new ControllerMakeCommandTest())->run();
}
