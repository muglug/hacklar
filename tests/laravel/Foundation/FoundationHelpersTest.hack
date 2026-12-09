namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\{Application, Mix, MixManifestNotFoundException};

/**
 * Port of laravel/framework tests/Foundation/FoundationHelpersTest.php.
 *
 * Hack differences: mix() is the Illuminate\Foundation\Mix class, built
 * over the public path (Laravel's app()->usePublicPath()) and called with
 * invoke(); each case uses its own temporary public directory, since the
 * manifest cache is keyed by path for the process. abort() is
 * Application::abort(), which throws Hacklar\HttpError carrying the
 * status, message and headers.
 * Left out: testCache and testEvents (the global cache() and event()
 * helpers are not ported: the typed facades replace them),
 * testMixIsSwappableForTests (Mix is constructed, not resolved from the
 * container), testAbortReceivesCodeAsSymfonyResponseInstance and
 * testAbortReceivesCodeAsResponableImplementation (abort takes a status
 * code; HttpResponseException carries responses)
 * and testBroadcastIfReturnsFakeOnFalse (no broadcast_if() helper).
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

    public function testAbortReceivesCodeAsInteger(): void {
        try {
            (new Application((string)\sys_get_temp_dir()))
                ->abort(400, 'Bad request', dict['X-FOO' => 'BAR']);
        } catch (\Hacklar\HttpError $e) {
            self::assertSame(400, $e->status);
            self::assertSame('Bad request', $e->getMessage());
            self::assertSame(dict['X-FOO' => 'BAR'], $e->headers);
        }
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
