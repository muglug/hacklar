namespace Hacklar\Test\Laravel\Auth;

use type HackCompat\Auth\AuthorizeArgument;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\{AuthorizationException, Gate};
use type Illuminate\Auth\Middleware\Authorize;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Routing\Middleware\SubstituteBindings;

/**
 * Port of laravel/framework tests/Auth/AuthorizeMiddlewareTest.php.
 *
 * Hack differences: Laravel's 'Authorize:ability,models' strings are typed
 * here: Authorize::models() takes AuthorizeArgument references
 * (route(), className(), value()) and the gate receives their values as a
 * vec; using($ability) returns the middleware closure. The gate is asked
 * for the request's principal, so each request carries one. An ability
 * callback reads an absent optional argument as a missing vec element.
 * Left out: testItCanGenerateDefinitionViaStaticMethod (middleware are
 * closures, not "class:parameters" strings).
 */
final class AuthorizeMiddlewareTest extends TestCase {
    private Router $router;
    private Gate<vec<mixed>> $gate;

    public function __construct() {
        $this->router = new Router();
        $this->gate = new Gate<vec<mixed>>(() ==> 'user');
    }

    <<__Override>>
    public function setUp(): void {
        $this->router = new Router();
        $this->gate = new Gate<vec<mixed>>(() ==> 'user');
    }

    private static function request(string $path): Request {
        $request = new Request('GET', '/'.$path);
        $request->principal = 'user';
        return $request;
    }

    private static function success(): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response('success', 200);
    }

    private function authorize(
        string $ability,
        AuthorizeArgument ...$models
    ): (function(Request, \HackCompat\Handler): Awaitable<Response>) {
        return Authorize::models($this->gate, ...$models)->using($ability);
    }

    private function bindings(): (function(
        Request,
        \HackCompat\Handler,
    ): Awaitable<Response>) {
        return (new SubstituteBindings($this->router))->middleware();
    }

    public async function testSimpleAbilityUnauthorized(): Awaitable<void> {
        $this->gate->define('view-dashboard', ($_user, $additional) ==> {
            self::assertNull($additional[0] ?? null);
            return false;
        });
        $this->router
            ->get('dashboard', self::success())
            ->middleware(vec[$this->authorize('view-dashboard')]);

        await self::assertThrowsAsync(
            AuthorizationException::class,
            () ==> $this->router->dispatch(self::request('dashboard')),
            'This action is unauthorized.',
        );
    }

    public async function testSimpleAbilityAuthorized(): Awaitable<void> {
        $this->gate->define('view-dashboard', ($_user, $_) ==> true);
        $this->router
            ->get('dashboard', self::success())
            ->middleware(vec[$this->authorize('view-dashboard')]);

        $response = await $this->router->dispatch(self::request('dashboard'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithStringParameter(
    ): Awaitable<void> {
        $this->gate->define(
            'view-dashboard',
            ($_user, $param) ==> ($param[0] ?? null) === 'some string',
        );
        $this->router
            ->get('dashboard', self::success())
            ->middleware(vec[
                $this->authorize(
                    'view-dashboard',
                    AuthorizeArgument::value('some string'),
                ),
            ]);

        $response = await $this->router->dispatch(self::request('dashboard'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithBackedEnumParameter(
    ): Awaitable<void> {
        $this->gate->define(
            AuthorizeMiddlewareTestAbility::ViewDashboard,
            ($_user, $_) ==> true,
        );
        $this->router
            ->get('dashboard', self::success())
            ->middleware(vec[
                $this->authorize(AuthorizeMiddlewareTestAbility::ViewDashboard),
            ]);

        $response = await $this->router->dispatch(self::request('dashboard'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithNullParameter(
    ): Awaitable<void> {
        $this->gate->define('view-dashboard', ($_user, $param) ==> {
            self::assertNull($param[0]);
            return true;
        });
        $this->router
            ->get('dashboard', self::success())
            ->middleware(vec[
                $this->authorize(
                    'view-dashboard',
                    AuthorizeArgument::value(null),
                ),
            ]);

        $response = await $this->router->dispatch(self::request('dashboard'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithOptionalParameter(
    ): Awaitable<void> {
        $post = new \stdClass();
        $this->router->bind('post', async ($_, $_) ==> $post);
        $this->gate->define('view-comments', ($_user, $_model) ==> true);
        $middleware = vec[
            $this->bindings(),
            $this->authorize('view-comments', AuthorizeArgument::route('post')),
        ];
        $this->router
            ->get('comments', self::success())
            ->middleware($middleware);
        $this->router
            ->get('posts/{post}/comments', self::success())
            ->middleware($middleware);

        $response = await $this->router
            ->dispatch(self::request('posts/1/comments'));
        self::assertSame('success', $response->body);
        $response = await $this->router->dispatch(self::request('comments'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithStringParameterFromRouteParameter(
    ): Awaitable<void> {
        $this->gate->define(
            'view-dashboard',
            ($_user, $param) ==> ($param[0] ?? null) === 'true',
        );
        $this->router
            ->get('dashboard/{route_parameter}', self::success())
            ->middleware(vec[
                $this->authorize(
                    'view-dashboard',
                    AuthorizeArgument::route('route_parameter'),
                ),
            ]);

        $response = await $this->router
            ->dispatch(self::request('dashboard/true'));
        self::assertSame('success', $response->body);
    }

    public async function testSimpleAbilityWithStringParameter0FromRouteParameter(
    ): Awaitable<void> {
        $this->gate->define(
            'view-dashboard',
            ($_user, $param) ==> ($param[0] ?? null) === '0',
        );
        $this->router
            ->get('dashboard/{route_parameter}', self::success())
            ->middleware(vec[
                $this->authorize(
                    'view-dashboard',
                    AuthorizeArgument::route('route_parameter'),
                ),
            ]);

        $response = await $this->router->dispatch(self::request('dashboard/0'));
        self::assertSame('success', $response->body);
    }

    public async function testModelTypeUnauthorized(): Awaitable<void> {
        $this->gate->define('create', ($_user, $model) ==> {
            self::assertSame(AuthorizeMiddlewareTestUser::class, $model[0]);
            return false;
        });
        $this->router
            ->get('users/create', self::success())
            ->middleware(vec[
                $this->bindings(),
                $this->authorize(
                    'create',
                    AuthorizeArgument::className(
                        AuthorizeMiddlewareTestUser::class,
                    ),
                ),
            ]);

        await self::assertThrowsAsync(
            AuthorizationException::class,
            () ==> $this->router->dispatch(self::request('users/create')),
            'This action is unauthorized.',
        );
    }

    public async function testModelTypeAuthorized(): Awaitable<void> {
        $this->gate->define('create', ($_user, $model) ==> {
            self::assertSame(AuthorizeMiddlewareTestUser::class, $model[0]);
            return true;
        });
        $this->router
            ->get('users/create', self::success())
            ->middleware(vec[
                $this->authorize(
                    'create',
                    AuthorizeArgument::className(
                        AuthorizeMiddlewareTestUser::class,
                    ),
                ),
            ]);

        $response = await $this->router
            ->dispatch(self::request('users/create'));
        self::assertSame('success', $response->body);
    }

    public async function testModelUnauthorized(): Awaitable<void> {
        $post = new \stdClass();
        $this->router->bind('post', async ($_, $_) ==> $post);
        $this->gate->define('edit', ($_user, $model) ==> {
            self::assertSame($post, $model[0]);
            return false;
        });
        $this->router
            ->get('posts/{post}/edit', self::success())
            ->middleware(vec[
                $this->bindings(),
                $this->authorize('edit', AuthorizeArgument::route('post')),
            ]);

        await self::assertThrowsAsync(
            AuthorizationException::class,
            () ==> $this->router->dispatch(self::request('posts/1/edit')),
            'This action is unauthorized.',
        );
    }

    public async function testModelAuthorized(): Awaitable<void> {
        $post = new \stdClass();
        $this->router->bind('post', async ($_, $_) ==> $post);
        $this->gate->define('edit', ($_user, $model) ==> {
            self::assertSame($post, $model[0]);
            return true;
        });
        $this->router
            ->get('posts/{post}/edit', self::success())
            ->middleware(vec[
                $this->bindings(),
                $this->authorize('edit', AuthorizeArgument::route('post')),
            ]);

        $response = await $this->router
            ->dispatch(self::request('posts/1/edit'));
        self::assertSame('success', $response->body);
    }

    public async function testModelInstanceAsParameter(): Awaitable<void> {
        $instance = new AuthorizeMiddlewareTestUser();
        $this->gate->define('success', ($_user, $model) ==> {
            self::assertSame($instance, $model[0]);
            return true;
        });

        await Authorize::models(
            $this->gate,
            AuthorizeArgument::value($instance),
        )
            ->handle(
                self::request('/'),
                async $_ ==> new Response('', 200),
                'success',
            );
    }
}

enum AuthorizeMiddlewareTestAbility: string as string {
    ViewDashboard = 'view-dashboard';
}

final class AuthorizeMiddlewareTestUser {}

<<__EntryPoint>>
async function laravel_auth_authorize_middleware_test(): Awaitable<void> {
    await (new AuthorizeMiddlewareTest())->run();
}
