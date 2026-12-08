namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Regex;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\Response;
use type Illuminate\Routing\{
    PendingSingletonResourceRegistration,
    ResourceActions,
    ResourceRegistrar,
    UrlGenerator,
};
use type Illuminate\Testing\TestResponse;

/**
 * Port of laravel/framework tests/Integration/Routing/RouteSingletonTest.php.
 *
 * The SingletonTestController, CreatableSingletonTestController and
 * NestedSingletonTestController fixtures become ResourceActions shapes
 * whose handlers answer "singleton <action>" (with " for <video>" when
 * nested). Route::singleton() and Route::apiSingleton() are the router's
 * pendingSingleton() and pendingApiSingleton(), registered explicitly with
 * register() where Laravel registers on destruct. route() is the URL
 * generator's route() given the router, and where() takes predicates.
 * The status checks of each case are written as (method, uri, status)
 * rows. Hack resource wildcards default to 'id' unless singular
 * parameters are on, which Laravel turns on by default, so the test case
 * turns them on for the nested singletons' {video} parameter.
 */
final class RouteSingletonTest extends ApplicationTestCase {
    <<__Override>>
    protected function setUp(): void {
        ResourceRegistrar::singularParameters();
    }

    <<__Override>>
    protected function tearDown(): void {
        ResourceRegistrar::singularParameters(false);
    }

    private static function actions(bool $nested = false): ResourceActions {
        $answer = (string $action) ==> async (
            \Illuminate\Http\Request $request,
        ) ==> {
            $suffix = $nested
                ? ' for '.(string)($request->route()?->parameter('video'))
                : '';
            return new Response('singleton '.$action.$suffix);
        };
        return shape(
            'create' => $answer('create'),
            'store' => $answer('store'),
            'show' => $answer('show'),
            'edit' => $answer('edit'),
            'update' => $answer('update'),
            'destroy' => $answer('destroy'),
        );
    }

    private function singleton(
        string $name,
        bool $nested = false,
    ): PendingSingletonResourceRegistration {
        return $this->app
            ->router()
            ->pendingSingleton($name, null, self::actions($nested));
    }

    private function apiSingleton(
        string $name,
    ): PendingSingletonResourceRegistration {
        return $this->app
            ->router()
            ->pendingApiSingleton($name, null, self::actions());
    }

    private function route(string $name): string {
        return $this->app
            ->get<UrlGenerator>()
            ->route($this->app->router(), $name);
    }

    private function send(
        string $method,
        string $uri,
    ): Awaitable<TestResponse> {
        switch ($method) {
            case 'get':
                return $this->get($uri);
            case 'post':
                return $this->post($uri);
            case 'put':
                return $this->put($uri);
            case 'patch':
                return $this->patch($uri);
            default:
                return $this->delete($uri);
        }
    }

    private async function assertResponses(
        vec<(string, string, int)> $rows,
    ): Awaitable<void> {
        foreach ($rows as list($method, $uri, $status)) {
            $response = await $this->send($method, $uri);
            self::assertEquals(
                $status,
                $response->getStatusCode(),
                $method.' '.$uri,
            );
        }
    }

    private async function assertContent(
        string $method,
        string $uri,
        string $content,
    ): Awaitable<void> {
        $response = await $this->send($method, $uri);
        self::assertEquals(200, $response->getStatusCode(), $method.' '.$uri);
        self::assertSame($content, $response->getContent());
    }

    public async function testSingletonDefaults(): Awaitable<void> {
        $this->singleton('avatar')->register();

        await $this->assertResponses(vec[tuple('get', '/avatar/create', 404)]);

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.show'),
        );
        await $this->assertContent('get', '/avatar', 'singleton show');

        self::assertSame(
            'http://localhost/avatar/edit',
            $this->route('avatar.edit'),
        );
        await $this->assertContent('get', '/avatar/edit', 'singleton edit');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.update'),
        );
        await $this->assertContent('put', '/avatar', 'singleton update');
        await $this->assertContent('patch', '/avatar', 'singleton update');
    }

    public async function testCreatableSingleton(): Awaitable<void> {
        $this->singleton('avatar')->creatable()->register();

        self::assertSame(
            'http://localhost/avatar/create',
            $this->route('avatar.create'),
        );
        await $this->assertContent('get', '/avatar/create', 'singleton create');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.store'),
        );
        await $this->assertContent('post', '/avatar', 'singleton store');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.destroy'),
        );
        await $this->assertContent('delete', '/avatar', 'singleton destroy');
    }

    public async function testCreatableSingletonOnly(): Awaitable<void> {
        $this->singleton('avatar')->creatable()->only('show')->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testCreatableSingletonExcept(): Awaitable<void> {
        $this->singleton('avatar')->creatable()->except('show')->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 405),
            tuple('get', '/avatar/create', 200),
            tuple('post', '/avatar', 200),
            tuple('get', '/avatar/edit', 200),
            tuple('put', '/avatar', 200),
            tuple('patch', '/avatar', 200),
            tuple('delete', '/avatar', 200),
        ]);
    }

    public async function testDestroyableSingleton(): Awaitable<void> {
        $this->singleton('avatar')->destroyable()->register();

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.show'),
        );
        await $this->assertContent('get', '/avatar', 'singleton show');

        self::assertSame(
            'http://localhost/avatar/edit',
            $this->route('avatar.edit'),
        );
        await $this->assertContent('get', '/avatar/edit', 'singleton edit');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.update'),
        );
        await $this->assertContent('put', '/avatar', 'singleton update');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.destroy'),
        );
        await $this->assertContent('delete', '/avatar', 'singleton destroy');
    }

    public async function testDestroyableSingletonOnly(): Awaitable<void> {
        $this->singleton('avatar')->destroyable()->only('destroy')->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 405),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 200),
        ]);
    }

    public async function testDestroyableSingletonExcept(): Awaitable<void> {
        $this->singleton('avatar')
            ->destroyable()
            ->except('destroy')
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 200),
            tuple('put', '/avatar', 200),
            tuple('patch', '/avatar', 200),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testCreatableDestroyableSingletonOnlyExceptTest(
    ): Awaitable<void> {
        $this->singleton('avatar')
            ->creatable()
            ->destroyable()
            ->only(vec['show'])
            ->except(vec['destroy'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testApiSingleton(): Awaitable<void> {
        $this->apiSingleton('avatar')->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
        ]);

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.update'),
        );
        await $this->assertContent('put', '/avatar', 'singleton update');
    }

    public async function testCreatableApiSingleton(): Awaitable<void> {
        $this->apiSingleton('avatar')->creatable()->register();

        await $this->assertResponses(vec[tuple('get', '/avatar/create', 404)]);

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.store'),
        );
        await $this->assertContent('post', '/avatar', 'singleton store');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.update'),
        );
        await $this->assertContent('put', '/avatar', 'singleton update');
    }

    public async function testCreatableApiSingletonOnly(): Awaitable<void> {
        $this->apiSingleton('avatar')
            ->creatable()
            ->only(vec['create', 'store'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 405),
            tuple('get', '/avatar/create', 200),
            tuple('post', '/avatar', 200),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testCreatableApiSingletonExcept(): Awaitable<void> {
        $this->apiSingleton('avatar')
            ->creatable()
            ->except(vec['create', 'store'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 200),
            tuple('patch', '/avatar', 200),
            tuple('delete', '/avatar', 200),
        ]);
    }

    public async function testDestroyableApiSingleton(): Awaitable<void> {
        $this->apiSingleton('avatar')->destroyable()->register();

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.show'),
        );
        await $this->assertContent('get', '/avatar', 'singleton show');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.update'),
        );
        await $this->assertContent('put', '/avatar', 'singleton update');

        self::assertSame(
            'http://localhost/avatar',
            $this->route('avatar.destroy'),
        );
        await $this->assertContent('delete', '/avatar', 'singleton destroy');
    }

    public async function testDestroyableApiSingletonOnly(): Awaitable<void> {
        $this->apiSingleton('avatar')
            ->destroyable()
            ->only(vec['destroy'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 405),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 200),
        ]);
    }

    public async function testDestroyableApiSingletonExcept(): Awaitable<void> {
        $this->apiSingleton('avatar')
            ->destroyable()
            ->except(vec['destroy', 'show'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 405),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 200),
            tuple('patch', '/avatar', 200),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testCreatableDestroyableApiSingletonOnlyExceptTest(
    ): Awaitable<void> {
        $this->apiSingleton('avatar')
            ->creatable()
            ->destroyable()
            ->only(vec['show'])
            ->except(vec['destroy'])
            ->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/create', 404),
            tuple('post', '/avatar', 405),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testSingletonOnly(): Awaitable<void> {
        $this->singleton('avatar')->only('show')->register();

        await $this->assertResponses(vec[
            tuple('get', '/avatar', 200),
            tuple('get', '/avatar/edit', 404),
            tuple('put', '/avatar', 405),
            tuple('patch', '/avatar', 405),
            tuple('delete', '/avatar', 405),
        ]);
    }

    public async function testSingletonExcept(): Awaitable<void> {
        $this->singleton('avatar')->except('show')->register();

        await $this->assertResponses(vec[tuple('get', '/avatar', 405)]);
        await $this->assertContent('get', '/avatar/edit', 'singleton edit');
        await $this->assertContent('put', '/avatar', 'singleton update');
        await $this->assertContent('patch', '/avatar', 'singleton update');
    }

    public function testSingletonName(): void {
        $this->singleton('avatar')->name('show', 'foo.show')->register();

        self::assertSame('http://localhost/avatar', $this->route('foo.show'));
    }

    public function testSingletonNames(): void {
        $this->singleton('avatar')
            ->names(dict['show' => 'foo.show'])
            ->register();

        self::assertSame('http://localhost/avatar', $this->route('foo.show'));
    }

    public async function testNestedSingleton(): Awaitable<void> {
        $this->singleton('videos.thumbnail', true)->register();

        await $this->assertNestedSingleton();
        await $this->assertResponses(
            vec[tuple('delete', '/videos/123/thumbnail', 405)],
        );
    }

    public async function testCreatableNestedSingleton(): Awaitable<void> {
        $this->singleton('videos.thumbnail', true)->creatable()->register();

        await $this->assertNestedSingleton();
        await $this->assertContent(
            'delete',
            '/videos/123/thumbnail',
            'singleton destroy for 123',
        );
    }

    public async function testDestroyableNestedSingleton(): Awaitable<void> {
        $this->singleton('videos.thumbnail', true)->destroyable()->register();

        await $this->assertNestedSingleton();
        await $this->assertContent(
            'delete',
            '/videos/123/thumbnail',
            'singleton destroy for 123',
        );
    }

    private async function assertNestedSingleton(): Awaitable<void> {
        await $this->assertContent(
            'get',
            '/videos/123/thumbnail',
            'singleton show for 123',
        );
        await $this->assertContent(
            'get',
            '/videos/123/thumbnail/edit',
            'singleton edit for 123',
        );
        await $this->assertContent(
            'put',
            '/videos/123/thumbnail',
            'singleton update for 123',
        );
        await $this->assertContent(
            'patch',
            '/videos/123/thumbnail',
            'singleton update for 123',
        );
    }

    public async function testNestedSingletonParameter(): Awaitable<void> {
        $this->singleton('v.thumbnail', true)
            ->parameter('v', 'video')
            ->register();

        await $this->assertContent(
            'get',
            '/v/123/thumbnail',
            'singleton show for 123',
        );
    }

    public async function testNestedSingletonParameters(): Awaitable<void> {
        $this->singleton('v.thumbnail', true)
            ->parameters(dict['v' => 'video'])
            ->register();

        await $this->assertContent(
            'get',
            '/v/123/thumbnail',
            'singleton show for 123',
        );
    }

    public async function testNestedSingletonWhere(): Awaitable<void> {
        $this->singleton('videos.thumbnail', true)
            ->where(dict[
                'video' => (string $v) ==> Regex\matches($v, re"/^[a-z]+$/"),
            ])
            ->register();

        await $this->assertResponses(
            vec[tuple('get', '/videos/123/thumbnail', 404)],
        );
    }

    public async function testPrefixedSingleton(): Awaitable<void> {
        $this->singleton('/user/avatar')->register();

        await $this->assertResponses(vec[tuple('get', '/user/avatar', 200)]);
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_route_singleton_test(
): Awaitable<void> {
    await (new RouteSingletonTest())->run();
}
