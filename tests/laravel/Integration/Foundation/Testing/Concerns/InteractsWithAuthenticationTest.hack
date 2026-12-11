namespace Hacklar\Test\Laravel\Integration\Foundation\Testing\Concerns;

use type HackCompat\Handler;
use type Hacklar\Sql;
use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Auth\Middleware\Authenticate;
use type Illuminate\Contracts\Auth\Guard;
use type Illuminate\Foundation\Application;
use type Illuminate\Hashing\BcryptHasher;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework
 * tests/Integration/Foundation/Testing/Concerns/InteractsWithAuthenticationTest.php.
 *
 * The users table is created in an in-memory SQLite database with the
 * username and is_active columns afterRefreshingDatabase() gives
 * Testbench's table, and the auth manager has the session guard "web"
 * and the request guard "api" over a database user provider (GenericUser
 * in place of Foundation\Auth\User). Guards are passed by object to
 * actingAs(), assertAuthenticated() and assertGuest(), the auth
 * middleware is an Authenticate instance (using('api') for auth:api), and
 * route('login') is the URL generator's route().
 */
final class InteractsWithAuthenticationTest
    extends \Illuminate\Foundation\Testing\TestCase {
    private ?AuthManager<GenericUser> $auth = null;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE users (id INTEGER PRIMARY KEY, username VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL, password VARCHAR(255) NOT NULL, is_active TINYINT NOT NULL DEFAULT 0)',
        ));
        $hasher = new BcryptHasher(dict['rounds' => 4]);
        await $db->execute(
            Sql::raw(
                'INSERT INTO users (username, email, password, is_active) VALUES (',
            )
                ->then(Sql::value('taylorotwell'))
                ->then(Sql::raw(', '))
                ->then(Sql::value('taylorotwell@laravel.com'))
                ->then(Sql::raw(', '))
                ->then(Sql::value($hasher->make('password')))
                ->then(Sql::raw(', 1)')),
        );
        $auth = AuthManager::database(
            $db,
            $hasher,
            'web',
            dict[
                'web' => shape('driver' => 'session', 'provider' => 'users'),
                'api' => shape('driver' => 'api', 'provider' => 'users'),
            ],
            dict[
                'users' => shape(
                    'table' => 'users',
                    'lookup' => keyset['id', 'username', 'email', 'is_active'],
                ),
            ],
        );
        $this->auth = $auth;
        return $app;
    }

    private function auth(): AuthManager<GenericUser> {
        return $this->auth as nonnull;
    }

    private async function user(): Awaitable<GenericUser> {
        $user = await $this->auth()
            ->createUserProvider('users')
            ?->retrieveByCredentials(dict['username' => 'taylorotwell']);
        return $user as nonnull;
    }

    private function meRoute(?string $guard = null): void {
        $authenticate = new Authenticate<GenericUser>($this->auth());
        $this->app()
            ->router()
            ->get(
                '/me',
                async (Request $request) ==> new Response(
                    'Hello '.
                    (string)$request->user<GenericUser>()
                        ?->getAttribute('username'),
                ),
            )
            ->middleware(vec[
                $guard is null
                    ? (Request $request, Handler $next) ==>
                        $authenticate->handle($request, $next)
                    : $authenticate->using($guard),
            ]);
    }

    private function guard(?string $name = null): Guard<GenericUser> {
        return $this->auth()->guard($name);
    }

    public async function testActingAsIsProperlyHandledForSessionAuth(
    ): Awaitable<void> {
        $this->meRoute();
        $user = await $this->user();

        (await $this->actingAs($user, $this->guard())->get('/me'))
            ->assertSuccessful()
            ->assertSeeText('Hello taylorotwell');
    }

    public async function testActingAsIsProperlyHandledForAuthViaRequest(
    ): Awaitable<void> {
        $this->meRoute('api');
        $this->auth()->viaRequest(
            'api',
            async ($request, $_provider) ==> $request->user<GenericUser>(),
            $user ==> $user->getAuthIdentifier(),
        );
        $user = await $this->user();

        (await $this->actingAs($user, $this->guard('api'))->get('/me'))
            ->assertSuccessful()
            ->assertSeeText('Hello taylorotwell');
    }

    public async function testActingAsGuestClearsTheUser(): Awaitable<void> {
        $this->meRoute();
        $router = $this->app()->router();
        $router->get('/login', async $_ ==> new Response('Login'))
            ->name('login');
        $user = await $this->user();

        $this->actingAs($user, $this->guard());
        await $this->assertAuthenticated($this->guard());
        (await $this->get('/me'))
            ->assertSuccessful()
            ->assertSeeText('Hello taylorotwell');

        $this->actingAsGuest();
        await $this->assertGuest($this->guard());
        (await $this->get('/me'))
            ->assertRedirect(
                $this->app()->get<UrlGenerator>()->route($router, 'login'),
            );
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_testing_concerns_interacts_with_authentication_test(
): Awaitable<void> {
    await (new InteractsWithAuthenticationTest())->run();
}
