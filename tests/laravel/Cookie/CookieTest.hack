namespace Hacklar\Test\Laravel\Cookie;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type HackCompat\Http\Cookie;
use type Illuminate\Cookie\CookieJar;

/**
 * Port of laravel/framework tests/Cookie/CookieTest.php.
 *
 * queue() takes a Cookie, so calls that passed make()'s arguments queue
 * $jar->make(...) instead, and named arguments become positional ones.
 * queued()'s default is always a callback, so plain defaults are wrapped
 * in one. Cases that read the private $queued property through reflection
 * read it through queued() and getQueuedCookies() instead.
 *
 * Left out:
 * - testQueuedCookiesWithInvalidParameter and the second half of
 *   testQueuedCookiesWithRepeatedValue: queue('invalidCookie') is a type
 *   error that the typechecker rejects, not a runtime ArgumentCountError.
 * - testUnqueueOnlyCookieForName: it checks that the name's empty entry is
 *   removed from the private property, which no public method can see.
 * - testCookieJarIsMacroable: the jar has no macros.
 */
final class CookieTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testCookiesAreCreatedWithProperOptions',
                async () ==> $this->testCookiesAreCreatedWithProperOptions(),
            ),
            tuple(
                'testCookiesAreCreatedWithProperOptionsUsingDefaultPathAndDomain',
                async () ==> $this
                    ->testCookiesAreCreatedWithProperOptionsUsingDefaultPathAndDomain(),
            ),
            tuple(
                'testCookiesCanSetSecureOptionUsingDefaultPathAndDomain',
                async () ==> $this
                    ->testCookiesCanSetSecureOptionUsingDefaultPathAndDomain(),
            ),
            tuple(
                'testQueuedCookiesWithoutName',
                async () ==> $this->testQueuedCookiesWithoutName(),
            ),
            tuple(
                'testQueuedCookiesWithHandlingEmptyValues',
                async () ==> $this->testQueuedCookiesWithHandlingEmptyValues(),
            ),
            tuple(
                'testQueuedCookiesWithRepeatedValue',
                async () ==> $this->testQueuedCookiesWithRepeatedValue(),
            ),
            tuple('testQueuedCookies', async () ==> $this->testQueuedCookies()),
            tuple(
                'testQueuedWithPath',
                async () ==> $this->testQueuedWithPath(),
            ),
            tuple(
                'testQueuedWithoutPath',
                async () ==> $this->testQueuedWithoutPath(),
            ),
            tuple(
                'testQueuedReturnsTheDefaultWhenTheCookieIsNotQueued',
                async () ==> $this
                    ->testQueuedReturnsTheDefaultWhenTheCookieIsNotQueued(),
            ),
            tuple(
                'testQueuedResolvesADefaultClosureOnlyOnce',
                async () ==> $this->testQueuedResolvesADefaultClosureOnlyOnce(),
            ),
            tuple(
                'testQueuedDoesNotResolveCookieNamesUsingDotNotation',
                async () ==> $this
                    ->testQueuedDoesNotResolveCookieNamesUsingDotNotation(),
            ),
            tuple(
                'testQueuedFindsCookieNamesContainingDots',
                async () ==> $this->testQueuedFindsCookieNamesContainingDots(),
            ),
            tuple('testHasQueued', async () ==> $this->testHasQueued()),
            tuple(
                'testHasQueuedWithPath',
                async () ==> $this->testHasQueuedWithPath(),
            ),
            tuple('testExpire', async () ==> $this->testExpire()),
            tuple('testUnqueue', async () ==> $this->testUnqueue()),
            tuple(
                'testUnqueueMultipleCookies',
                async () ==> $this->testUnqueueMultipleCookies(),
            ),
            tuple(
                'testUnqueueWithPath',
                async () ==> $this->testUnqueueWithPath(),
            ),
            tuple('testQueueCookie', async () ==> $this->testQueueCookie()),
            tuple(
                'testQueueWithCreatingNewCookie',
                async () ==> $this->testQueueWithCreatingNewCookie(),
            ),
            tuple(
                'testQueueWithNamedArguments',
                async () ==> $this->testQueueWithNamedArguments(),
            ),
            tuple(
                'testGetQueuedCookies',
                async () ==> $this->testGetQueuedCookies(),
            ),
            tuple(
                'testFlushQueuedCookies',
                async () ==> $this->testFlushQueuedCookies(),
            ),
        ];
    }

    public function testCookiesAreCreatedWithProperOptions(): void {
        $cookie = $this->getCreator();
        $cookie->setDefaultPathAndDomain('foo', 'bar');
        $c = $cookie->make(
            'color',
            'blue',
            10,
            '/path',
            '/domain',
            true,
            false,
            false,
            'lax',
        );
        self::assertSame('blue', $c->getValue());
        self::assertFalse($c->isHttpOnly());
        self::assertTrue($c->isSecure());
        self::assertSame('/domain', $c->getDomain());
        self::assertSame('/path', $c->getPath());
        self::assertSame('lax', $c->getSameSite());

        $c2 = $cookie->forever(
            'color',
            'blue',
            '/path',
            '/domain',
            true,
            false,
            false,
            'strict',
        );
        self::assertSame('blue', $c2->getValue());
        self::assertFalse($c2->isHttpOnly());
        self::assertTrue($c2->isSecure());
        self::assertSame('/domain', $c2->getDomain());
        self::assertSame('/path', $c2->getPath());
        self::assertSame('strict', $c2->getSameSite());

        $c3 = $cookie->forget('color');
        self::assertNull($c3->getValue());
        self::assertTrue($c3->getExpiresTime() < \time());
    }

    public function testCookiesAreCreatedWithProperOptionsUsingDefaultPathAndDomain(
    ): void {
        $cookie = $this->getCreator();
        $cookie->setDefaultPathAndDomain('/path', '/domain', true, 'lax');
        $c = $cookie->make('color', 'blue');
        self::assertSame('blue', $c->getValue());
        self::assertTrue($c->isSecure());
        self::assertSame('/domain', $c->getDomain());
        self::assertSame('/path', $c->getPath());
        self::assertSame('lax', $c->getSameSite());
        self::assertTrue($c->isHttpOnly());
    }

    public function testCookiesCanSetSecureOptionUsingDefaultPathAndDomain(
    ): void {
        $cookie = $this->getCreator();
        $cookie->setDefaultPathAndDomain('/path', '/domain', true, 'lax');
        $c = $cookie->make('color', 'blue', 10, null, null, false);
        self::assertSame('blue', $c->getValue());
        self::assertFalse($c->isSecure());
        self::assertSame('/domain', $c->getDomain());
        self::assertSame('/path', $c->getPath());
        self::assertSame('lax', $c->getSameSite());
    }

    public function testQueuedCookiesWithoutName(): void {
        self::assertThrows(\InvalidArgumentException::class, () ==> {
            $cookie = $this->getCreator();
            $cookie->queue($cookie->make('', 'bar'));
        });
    }

    public function testQueuedCookiesWithHandlingEmptyValues(): void {
        $cookie = $this->getCreator();
        $cookie->queue($cookie->make('foo', ''));
        self::assertTrue($cookie->hasQueued('foo'));
        self::assertSame('', $cookie->queued('foo')?->getValue());
    }

    public function testQueuedCookiesWithRepeatedValue(): void {
        $cookie = $this->getCreator();
        $cookie->queue($cookie->make('foo', 'newBar'));
        self::assertTrue($cookie->hasQueued('foo'));
        self::assertSame('newBar', $cookie->queued('foo')?->getValue());
    }

    public function testQueuedCookies(): void {
        $cookie = $this->getCreator();
        self::assertSame(vec[], $cookie->getQueuedCookies());
        self::assertFalse($cookie->hasQueued('foo'));
        $cookie->queue($cookie->make('foo', 'bar'));
        self::assertTrue($cookie->hasQueued('foo'));
        self::assertTrue($cookie->queued('foo') is Cookie);
        $cookie->queue($cookie->make('qu', 'ux'));
        self::assertTrue($cookie->hasQueued('qu'));
        self::assertTrue($cookie->queued('qu') is Cookie);
    }

    public function testQueuedWithPath(): void {
        $cookieJar = $this->getCreator();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        self::assertEquals(
            $cookieOne,
            $cookieJar->queued('foo', null, '/path'),
        );
        self::assertEquals($cookieTwo, $cookieJar->queued('foo', null, '/'));
    }

    public function testQueuedWithoutPath(): void {
        $cookieJar = $this->getCreator();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        self::assertEquals($cookieTwo, $cookieJar->queued('foo'));
    }

    public function testQueuedReturnsTheDefaultWhenTheCookieIsNotQueued(
    ): void {
        $cookieJar = $this->getCreator();
        $fallback = $cookieJar->make('fallback', 'bar');
        $cookieJar->queue($cookieJar->make('foo', 'bar', 0, '/path'));

        self::assertNull($cookieJar->queued('nonexistent'));
        self::assertSame(
            $fallback,
            $cookieJar->queued('nonexistent', () ==> $fallback),
        );
        self::assertSame(
            'bar',
            $cookieJar->queued('nonexistent', () ==> 'bar'),
        );
        self::assertSame(
            'bar',
            $cookieJar->queued('nonexistent', () ==> 'bar'),
        );
        self::assertSame(
            $fallback,
            $cookieJar->queued('nonexistent', () ==> $fallback, '/path'),
        );
        self::assertSame(
            $fallback,
            $cookieJar->queued('foo', () ==> $fallback, '/wrongPath'),
        );
    }

    public function testQueuedResolvesADefaultClosureOnlyOnce(): void {
        $cookieJar = $this->getCreator();
        $invocations = new \HH\Lib\Ref(0);
        $default = () ==> {
            $invocations->value++;

            return 'bar';
        };

        self::assertSame(
            'bar',
            $cookieJar->queued('nonexistent', $default, '/path'),
        );
        self::assertSame(1, $invocations->value);
    }

    public function testQueuedDoesNotResolveCookieNamesUsingDotNotation(
    ): void {
        $cookieJar = $this->getCreator();
        $cookieJar->queue($cookieJar->make('foo', 'bar', 0, 'path'));

        self::assertNull($cookieJar->queued('foo.path'));
        self::assertSame(
            'fallback',
            $cookieJar->queued('foo.path', () ==> 'fallback'),
        );
        self::assertFalse($cookieJar->hasQueued('foo.path'));
    }

    public function testQueuedFindsCookieNamesContainingDots(): void {
        $cookieJar = $this->getCreator();
        $cookie = $cookieJar->make('foo.path', 'bar');
        $cookieJar->queue($cookie);

        self::assertSame($cookie, $cookieJar->queued('foo.path'));
        self::assertTrue($cookieJar->hasQueued('foo.path'));
    }

    public function testHasQueued(): void {
        $cookieJar = $this->getCreator();
        // test empty queue
        self::assertFalse($cookieJar->hasQueued('foo'));

        $cookie = $cookieJar->make('foo', 'bar');
        $cookieJar->queue($cookie);
        self::assertTrue($cookieJar->hasQueued('foo'));
        self::assertFalse($cookieJar->hasQueued('nonexistent'));
    }

    public function testHasQueuedWithPath(): void {
        $cookieJar = $this->getCreator();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        self::assertTrue($cookieJar->hasQueued('foo', '/path'));
        self::assertTrue($cookieJar->hasQueued('foo', '/'));
        self::assertFalse($cookieJar->hasQueued('foo', '/wrongPath'));
    }

    public function testExpire(): void {
        $cookieJar = $this->getCreator();
        self::assertSame(0, C\count($cookieJar->getQueuedCookies()));

        $cookieJar->expire('foobar', '/path', '/domain');

        $cookie = $cookieJar->queued('foobar');
        invariant($cookie is nonnull, 'The expired cookie is queued');
        self::assertSame('foobar', $cookie->getName());
        self::assertEquals(null, $cookie->getValue());
        self::assertSame('/path', $cookie->getPath());
        self::assertSame('/domain', $cookie->getDomain());
        self::assertTrue($cookie->getExpiresTime() < \time());
        self::assertSame(1, C\count($cookieJar->getQueuedCookies()));
    }

    public function testUnqueue(): void {
        $cookie = $this->getCreator();

        $cookie->unqueue('nonexistent');
        self::assertSame(vec[], $cookie->getQueuedCookies());

        $cookie->queue($cookie->make('foo', 'bar'));
        $cookie->unqueue('foo');
        self::assertSame(vec[], $cookie->getQueuedCookies());
    }

    public function testUnqueueMultipleCookies(): void {
        $cookie = $this->getCreator();
        $cookie->queue($cookie->make('foo', 'bar'));
        $cookie->queue($cookie->make('baz', 'qux'));
        $cookie->unqueue('foo');
        self::assertTrue($cookie->hasQueued('baz'));
        self::assertFalse($cookie->hasQueued('foo'));
    }

    // Laravel compares the private property with ['foo' => ['/' => $two]].
    public function testUnqueueWithPath(): void {
        $cookieJar = $this->getCreator();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        $cookieJar->unqueue('foo', '/path');
        self::assertEquals(vec[$cookieTwo], $cookieJar->getQueuedCookies());
        self::assertSame($cookieTwo, $cookieJar->queued('foo', null, '/'));
    }

    // Laravel compares the private property with ['foo' => ['/path' => $c]].
    public function testQueueCookie(): void {
        $cookieJar = $this->getCreator();
        $cookie = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieJar->queue($cookie);
        self::assertEquals(vec[$cookie], $cookieJar->getQueuedCookies());
        self::assertSame($cookie, $cookieJar->queued('foo', null, '/path'));
    }

    // Laravel compares the private property with
    // ['foo' => ['/path' => new Cookie('foo', 'bar', 0, '/path')]].
    public function testQueueWithCreatingNewCookie(): void {
        $cookieJar = $this->getCreator();
        $cookieJar->queue($cookieJar->make('foo', 'bar', 0, '/path'));
        $expected = new Cookie('foo', 'bar', 0, '/path');
        self::assertEquals(vec[$expected], $cookieJar->getQueuedCookies());
        self::assertEquals($expected, $cookieJar->queued('foo', null, '/path'));
    }

    public function testQueueWithNamedArguments(): void {
        $cookieJar = $this->getCreator();
        $cookieJar->queue(
            $cookieJar->make(
                'foo',
                'bar',
                60,
                null,
                null,
                true,
                true,
                false,
                'none',
            ),
        );
        $cookie = $cookieJar->queued('foo');
        invariant($cookie is nonnull, 'The cookie is queued');

        self::assertSame('/', $cookie->getPath());
        self::assertNull($cookie->getDomain());
        self::assertTrue($cookie->isSecure());
        self::assertSame('none', $cookie->getSameSite());
    }

    public function testGetQueuedCookies(): void {
        $cookieJar = $this->getCreator();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieThree = $cookieJar->make('oof', 'bar', 0, '/path');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        $cookieJar->queue($cookieThree);
        self::assertEquals(
            vec[$cookieOne, $cookieTwo, $cookieThree],
            $cookieJar->getQueuedCookies(),
        );
    }

    public function testFlushQueuedCookies(): void {
        $cookieJar = $this->getCreator();
        $cookieJar->queue($cookieJar->make('foo', 'bar', 0, '/path'));
        $cookieJar->queue($cookieJar->make('foo', 'rab', 0, '/'));
        self::assertSame(2, C\count($cookieJar->getQueuedCookies()));

        $cookieJar->flushQueuedCookies();
        self::assertSame(vec[], $cookieJar->getQueuedCookies());
    }

    public function getCreator(): CookieJar {
        return new CookieJar();
    }
}

<<__EntryPoint>>
async function laravel_cookie_cookie_test(): Awaitable<void> {
    await (new CookieTest())->run();
}
