namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\{Application, Mix, MixManifestNotFoundException};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\HttpResponseException;
use type Illuminate\Pagination\PaginationState;
use type Illuminate\Session\{ArraySessionHandler, Store};
use type Illuminate\Support\Facades\Facade;

/**
 * Port of laravel/framework tests/Foundation/FoundationHelpersTest.php.
 *
 * Hack differences: mix() is the Illuminate\Foundation\Mix class, built
 * over the public path (Laravel's app()->usePublicPath()) and called with
 * invoke(); each case uses its own temporary public directory, since the
 * manifest cache is keyed by path for the process. abort() throws
 * Hacklar\HttpError carrying the status, message and headers, as
 * Application::abort() does.
 * Left out: testCache and testEvents (the global cache() and event()
 * helpers are not ported: the typed facades replace them),
 * testMixIsSwappableForTests (Mix is constructed, not resolved from the
 * container), testAbortReceivesCodeAsResponableImplementation (abort()
 * takes a status code or a response; a case type cannot also hold the
 * Responsable interface, so callers pass its toResponse())
 * and testBroadcastIfReturnsFakeOnFalse (no broadcast_if() helper).
 * The cases after testAbortReceivesCodeAsInteger are Hack-only and cover
 * the other Foundation helpers.
 */
final class FoundationHelpersTest extends TestCase {
    private string $public = '';

    <<__Override>>
    protected function setUp(): void {
        $this->public =
            \sys_get_temp_dir().'/laravel-mix-'.\bin2hex(\random_bytes(6));
        \mkdir($this->public, 0777, true);
    }

    <<__Override>>
    protected function tearDown(): void {
        foreach (
            vec[
                '/mix/hot',
                '/mix/mix-manifest.json',
                '/hot',
                '/mix-manifest.json',
            ] as $file
        )
            if (\is_file($this->public.$file)) \unlink($this->public.$file);
        if (\is_dir($this->public.'/mix')) \rmdir($this->public.'/mix');
        \rmdir($this->public);
    }

    public function testMixDoesNotIncludeHost(): void {
        $manifest = $this->makeManifest();

        $result = $this->mix()->invoke('/unversioned.css');

        self::assertSame('/versioned.css', $result->toHtml());
        \unlink($manifest);
    }

    public function testMixCachesManifestForSubsequentCalls(): void {
        $manifest = $this->makeManifest();
        $this->mix()->invoke('unversioned.css');
        \unlink($manifest);

        $result = $this->mix()->invoke('/unversioned.css');

        self::assertSame('/versioned.css', $result->toHtml());
    }

    public function testMixAssetMissingStartingSlashHaveItAdded(): void {
        $manifest = $this->makeManifest();

        $result = $this->mix()->invoke('unversioned.css');

        self::assertSame('/versioned.css', $result->toHtml());
        \unlink($manifest);
    }

    public function testMixMissingManifestThrowsException(): void {
        try {
            $this->mix()->invoke('unversioned.css', 'missing');
            self::fail('No MixManifestNotFoundException was thrown.');
        } catch (MixManifestNotFoundException $e) {
            self::assertStringContainsString(
                'Mix manifest not found',
                $e->getMessage(),
            );
        }
    }

    public function testMixWithManifestDirectory(): void {
        \mkdir($this->public.'/mix');
        $this->makeManifest('mix');

        $result = $this->mix()->invoke('unversioned.css', 'mix');

        self::assertSame('/mix/versioned.css', $result->toHtml());
    }

    public function testMixManifestDirectoryMissingStartingSlashHasItAdded(
    ): void {
        \mkdir($this->public.'/mix');
        $this->makeManifest('/mix');

        $result = $this->mix()->invoke('unversioned.css', 'mix');

        self::assertSame('/mix/versioned.css', $result->toHtml());
    }

    public function testMixHotModuleReloadingGetsUrlFromFileWithHttps(): void {
        $this->makeHotModuleReloadFile('https://laravel.com/docs');

        $result = $this->mix()->invoke('unversioned.css');

        self::assertSame(
            '//laravel.com/docs/unversioned.css',
            $result->toHtml(),
        );
    }

    public function testMixHotModuleReloadingGetsUrlFromFileWithHttp(): void {
        $this->makeHotModuleReloadFile('http://laravel.com/docs');

        $result = $this->mix()->invoke('unversioned.css');

        self::assertSame(
            '//laravel.com/docs/unversioned.css',
            $result->toHtml(),
        );
    }

    public function testMixHotModuleReloadingGetsUrlFromFileWithManifestDirectoryAndHttps(
    ): void {
        \mkdir($this->public.'/mix');
        $this->makeHotModuleReloadFile('https://laravel.com/docs', 'mix');

        $result = $this->mix()->invoke('unversioned.css', 'mix');

        self::assertSame(
            '//laravel.com/docs/unversioned.css',
            $result->toHtml(),
        );
    }

    public function testMixHotModuleReloadingGetsUrlFromFileWithManifestDirectoryAndHttp(
    ): void {
        \mkdir($this->public.'/mix');
        $this->makeHotModuleReloadFile('http://laravel.com/docs', 'mix');

        $result = $this->mix()->invoke('unversioned.css', 'mix');

        self::assertSame(
            '//laravel.com/docs/unversioned.css',
            $result->toHtml(),
        );
    }

    public function testMixHotModuleReloadingUsesLocalhostIfNoHttpScheme(
    ): void {
        $this->makeHotModuleReloadFile('');

        $result = $this->mix()->invoke('unversioned.css');

        self::assertSame('//localhost:8080/unversioned.css', $result->toHtml());
    }

    public function testMixHotModuleReloadingWithManifestDirectoryUsesLocalhostIfNoHttpScheme(
    ): void {
        \mkdir($this->public.'/mix');
        $this->makeHotModuleReloadFile('', 'mix');

        $result = $this->mix()->invoke('unversioned.css', 'mix');

        self::assertSame('//localhost:8080/unversioned.css', $result->toHtml());
    }

    public function testAbortReceivesCodeAsSymfonyResponseInstance(): void {
        $code = new Response();
        try {
            \abort($code);
        } catch (HttpResponseException $ex) {
            self::assertSame($code, $ex->getResponse());
        }
    }

    public function testAbortReceivesCodeAsInteger(): void {
        try {
            \abort(400, 'Bad request', dict['X-FOO' => 'BAR']);
        } catch (\Hacklar\HttpError $e) {
            self::assertSame(400, $e->status);
            self::assertSame('Bad request', $e->getMessage());
            self::assertSame(dict['X-FOO' => 'BAR'], $e->headers);
        }
    }

    public function testAbortIfAndAbortUnless(): void {
        \abort_if(false, 404);
        \abort_unless(true, 404);
        self::assertThrows(
            \Hacklar\HttpError::class,
            () ==> \abort_if(true, 404, 'Gone'),
            'Gone',
        );
        self::assertThrows(
            \Hacklar\HttpError::class,
            () ==> \abort_unless(false, 403, 'Denied'),
            'Denied',
        );
    }

    public function testPathHelpersUseTheApplicationPaths(): void {
        $app = $this->application();
        self::assertSame($app->basePath('x'), \base_path('x'));
        self::assertSame($app->path('Models'), \app_path('Models'));
        self::assertSame($app->configPath('app.php'), \config_path('app.php'));
        self::assertSame(
            $app->databasePath('seed.sql'),
            \database_path('seed.sql'),
        );
        self::assertSame($app->langPath('en'), \lang_path('en'));
        self::assertSame($app->publicPath('css'), \public_path('css'));
        self::assertSame($app->resourcePath('views'), \resource_path('views'));
        self::assertSame($app->storagePath('logs'), \storage_path('logs'));
    }

    public async function testRedirectBackAndResponseUseTheCurrentRequest(
    ): Awaitable<void> {
        $this->application();
        $request = new Request('GET', '/form');
        $request->headers['host'] = 'localhost';
        $request->headers['referer'] = 'http://localhost/previous';
        await PaginationState::resolveUsing(
            $request,
            async () ==> {
                $redirect = \redirect('/system', 303);
                self::assertSame(303, $redirect->getStatusCode());
                // Local targets stay relative, as Redirector::to() keeps them.
                self::assertSame('/system', $redirect->getTargetUrl());
                self::assertSame(
                    'https://localhost/secure',
                    \redirect('/secure', 302, dict[], true)->getTargetUrl(),
                );
                self::assertSame('/previous', \back()->getTargetUrl());
                $response = \response('Created', 201, dict['X-A' => 'b']);
                self::assertSame('Created', $response->getContent());
                self::assertSame(201, $response->getStatusCode());
                self::assertSame('b', $response->headers['X-A'] ?? null);
            },
        );
        $other = new Request('GET', '/other');
        await PaginationState::resolveUsing(
            $other,
            async () ==> {
                // The facade's cached redirector follows each request.
                self::assertSame(
                    '/form',
                    \back(302, dict[], '/form')->getTargetUrl(),
                );
            },
        );
    }

    public async function testCsrfAndSessionHelpersUseTheCurrentRequest(
    ): Awaitable<void> {
        $session = new Store('session', new ArraySessionHandler(120));
        $request = new Request('GET', '/');
        $request->setLaravelSession($session);
        $request->csrfToken = 'token-value';
        await PaginationState::resolveUsing(
            $request,
            async () ==> {
                self::assertSame('token-value', \csrf_token());
                self::assertSame(
                    '<input type="hidden" name="_token" value="token-value" autocomplete="off">',
                    await \csrf_field()->toStringAsync(),
                );
                self::assertSame($session, \session());
            },
        );
        self::assertThrows(
            \RuntimeException::class,
            () ==> \csrf_token(),
            'csrf_token() needs a request being handled.',
        );
    }

    private function application(): Application {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withProviders(vec[
                \Illuminate\View\ViewServiceProvider::class,
                \Illuminate\Routing\RoutingServiceProvider::class,
            ])
            ->create();
        $app->boot();
        $app->instance<\Illuminate\Routing\UrlGenerator>(
            new \Illuminate\Routing\UrlGenerator(
                'http://localhost',
                'test-signing-key',
            ),
        );
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication($app);
        return $app;
    }

    private function mix(): Mix {
        return new Mix($this->public);
    }

    private function makeHotModuleReloadFile(
        string $url,
        string $directory = '',
    ): void {
        $path = $this->public.self::finish($directory).'hot';
        // Laravel mix when run 'hot' has a new line after the url.
        \file_put_contents($path, $url."\n");
    }

    private function makeManifest(string $directory = ''): string {
        $path = $this->public.self::finish($directory).'mix-manifest.json';
        \file_put_contents(
            $path,
            \json_encode(
                dict['/unversioned.css' => '/versioned.css'],
                \JSON_PRETTY_PRINT | \JSON_UNESCAPED_SLASHES,
            ),
        );
        return $path;
    }

    private static function finish(string $directory): string {
        $directory = \HH\Lib\Str\trim_left($directory, '/');
        return $directory === '' ? '/' : '/'.$directory.'/';
    }
}

<<__EntryPoint>>
async function laravel_foundation_foundation_helpers_test(): Awaitable<void> {
    await (new FoundationHelpersTest())->run();
}
