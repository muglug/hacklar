namespace Hacklar\Test\Laravel\Integration\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\{Mix, MixFileNotFoundException};

/**
 * Port of laravel/framework tests/Integration/Foundation/FoundationHelpersTest.php.
 *
 * Hack differences: mix() is the Illuminate\Foundation\Mix class, which
 * takes the public path, the app.debug flag and the reporter (Laravel's
 * report() through the exception handler) as constructor arguments, so
 * the reporting cases pass a recording callback in place of FakeHandler
 * and WithConfig('app.debug').
 * Left out: testRescue (no rescue() helper: Hack code uses try/catch),
 * testMixOnlyThrowsAndReportsOneExceptionWhenAssetIsMissingFromManifestWhenInDebugMode
 * (the mix() call inside a route reports through the application's
 * exception handler, which owns the debug setting; Mix itself throws
 * without reporting in debug mode, covered here), and testFakeReturnsSameInstance
 * and testFakeUsesLocale (no Faker port).
 */
final class FoundationHelpersTest extends TestCase {
    private string $public = '';

    <<__Override>>
    protected function setUp(): void {
        $this->public =
            \sys_get_temp_dir().'/laravel-mix-'.\bin2hex(\random_bytes(6));
        \mkdir($this->public, 0777, true);
        \file_put_contents(
            $this->public.'/mix-manifest.json',
            \json_encode(
                dict['/unversioned.css' => '/versioned.css'],
                \JSON_PRETTY_PRINT | \JSON_UNESCAPED_SLASHES,
            ),
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        \unlink($this->public.'/mix-manifest.json');
        \rmdir($this->public);
    }

    public function testMixReportsExceptionWhenAssetIsMissingFromManifest(
    ): void {
        $reported = new \HH\Lib\Ref(vec<\Throwable>[]);
        $mix = new Mix(
            $this->public,
            '',
            null,
            false,
            $e ==> {
                $reported->value[] = $e;
            },
        );

        $mix->invoke('missing.js');

        self::assertInstanceOf(\Exception::class, $reported->value[0]);
        self::assertSame(
            'Unable to locate Mix file: /missing.js.',
            $reported->value[0]->getMessage(),
        );
    }

    public function testMixSilentlyFailsWhenAssetIsMissingFromManifestWhenNotInDebugMode(
    ): void {
        $path = (new Mix($this->public, '', null, false))->invoke('missing.js');

        self::assertSame('/missing.js', $path->toHtml());
    }

    public function testMixThrowsExceptionWhenAssetIsMissingFromManifestWhenInDebugMode(
    ): void {
        self::assertThrows(
            MixFileNotFoundException::class,
            () ==>
                (new Mix($this->public, '', null, true))->invoke('missing.js'),
            'Unable to locate Mix file: /missing.js.',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_foundation_helpers_test(
): Awaitable<void> {
    await (new FoundationHelpersTest())->run();
}
