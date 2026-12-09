namespace Hacklar\Test\Laravel\Integration\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Http\Middleware\PreventRequestForgery;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Integration/Http/Middleware/PreventRequestForgeryExceptTest.php.
 *
 * Hack differences: the middleware takes no application or encrypter, so
 * the stub is built bare; except() configures the global exclusions as in
 * Laravel.
 */
final class PreventRequestForgeryExceptTest extends TestCase {
    private PreventRequestForgeryExceptStub $stub;
    private Request $request;

    public function __construct() {
        $this->stub = new PreventRequestForgeryExceptStub();
        $this->request = Request::create('http://example.com/foo/bar', 'POST');
    }

    <<__Override>>
    protected function setUp(): void {
        PreventRequestForgeryExceptStub::except(vec['/globally/ignored']);
        $this->stub = new PreventRequestForgeryExceptStub();
        $this->request = Request::create('http://example.com/foo/bar', 'POST');
    }

    <<__Override>>
    protected function tearDown(): void {
        PreventRequestForgery::flushState();
    }

    public function testItCanExceptPaths(): void {
        $this->assertMatchingExcept(vec['/foo/bar']);
        $this->assertMatchingExcept(vec['foo/bar']);
        $this->assertNonMatchingExcept(vec['/bar/foo']);
    }

    public function testPathsCanBeGloballyIgnored(): void {
        $this->request =
            Request::create('http://example.com/globally/ignored', 'POST');

        $this->assertMatchingExcept(vec['globally/ignored']);
    }

    public function testItCanExceptWildcardPaths(): void {
        $this->assertMatchingExcept(vec['/foo/*']);
        $this->assertNonMatchingExcept(vec['/bar*']);
    }

    public function testItCanExceptFullUrlPaths(): void {
        $this->assertMatchingExcept(vec['http://example.com/foo/bar']);
        $this->assertMatchingExcept(vec['http://example.com/foo/bar/']);

        $this->assertNonMatchingExcept(vec['https://example.com/foo/bar/']);
        $this->assertNonMatchingExcept(vec['http://foobar.com/']);
    }

    public function testItCanExceptFullUrlWildcardPaths(): void {
        $this->assertMatchingExcept(vec['http://example.com/*']);
        $this->assertMatchingExcept(vec['*example.com*']);

        $this->request = Request::create('https://example.com', 'POST');

        $this->assertMatchingExcept(vec['*example.com']);
    }

    private function assertMatchingExcept(
        vec<string> $except,
        bool $bool = true,
    ): void {
        self::assertSame(
            $bool,
            $this->stub->setExcept($except)->checkInExceptArray($this->request),
        );
    }

    private function assertNonMatchingExcept(vec<string> $except): void {
        $this->assertMatchingExcept($except, false);
    }
}

final class PreventRequestForgeryExceptStub extends PreventRequestForgery {
    public function checkInExceptArray(Request $request): bool {
        return $this->inExceptArray($request);
    }

    public function setExcept(vec<string> $except): this {
        $this->except = $except;
        return $this;
    }
}

<<__EntryPoint>>
async function laravel_integration_http_middleware_prevent_request_forgery_except_test(
): Awaitable<void> {
    await (new PreventRequestForgeryExceptTest())->run();
}
