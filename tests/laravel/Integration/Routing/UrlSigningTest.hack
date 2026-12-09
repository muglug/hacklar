namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HH\Lib\Ref;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Router, UrlGenerator};
use type Illuminate\Routing\Exceptions\InvalidSignatureException;
use type Illuminate\Routing\Middleware\ValidateSignature;

/**
 * Port of laravel/framework tests/Integration/Routing/UrlSigningTest.php.
 *
 * The URL generator is built with the app key (and the previous keys, or
 * a key resolver standing in for changing app.key) and the application's
 * Hacklar\Clock, which travelTo() sets where Laravel calls
 * Carbon::setTestNow(). Signing and checking take the router and the URL
 * generator explicitly. Route parameters are strings, so a route key is
 * passed as its string. ValidateSignature is an instance whose absolute()
 * and relative() return the 'signed' and 'signed:relative' middleware; it
 * is final, so the anonymous ignore-list subclass is handle() called with
 * the ignore list.
 *
 * Left out:
 * - testSignedUrlWithNullParameter and the 'paramEmpty' part of
 *   testSignedUrlParametersParsedCorrectly: parameters are a
 *   dict<string, string>, which has no list-style value-less entries.
 * - testSignedUrlPrefersVaporRawQueryStringOverQueryString and
 *   testSignedUrlIsInvalidWhenVaporRawQueryStringDoesNotMatch: the Hack
 *   request carries its raw query string itself; there is no Vapor server
 *   variable.
 * - testSignedMiddlewareWithRoutableParameter: the UrlRoutable stub given
 *   as the whole parameter list is PHP-only; the route key case is
 *   testSigningUrlWithCustomRouteSlug.
 * - the '*' and '[a-z]+' half of testUnusualExceptedParametersWorksAsExpected:
 *   an ignored query name must be canonical here (a signature check
 *   rejects names the query parser could normalize to another parameter).
 * - testItCanGenerateMiddlewareDefinitionViaStaticMethod: middleware are
 *   closures, not "class:arguments" strings.
 */
final class UrlSigningTest extends ApplicationTestCase {
    const string KEY = 'AckfSECXIvnK5r28GVIWUAxmbBSjTsmF';

    private ?UrlGenerator $urls = null;

    <<__Override>>
    protected function setUp(): void {
        parent::setUp();
        $this->urls = null;
    }

    private function urls(): UrlGenerator {
        $urls = $this->urls;
        if ($urls is null) {
            $urls = new UrlGenerator(
                'http://localhost',
                self::KEY,
                vec[],
                $this->clock(),
            );
            $this->urls = $urls;
            $this->app()->instance<UrlGenerator>($urls);
        }
        return $urls;
    }

    private function router(): Router {
        return $this->app()->router();
    }

    private function fooRoute(
        ?(function(Request): bool) $valid = null,
    ): \Illuminate\Routing\Route {
        $urls = $this->urls();
        $valid ??= (Request $request) ==> $request->hasValidSignature($urls);
        return $this->router()
            ->get(
                '/foo/{id}',
                async $request ==>
                    new Response($valid($request) ? 'valid' : 'invalid'),
            )
            ->name('foo');
    }

    private function sign(
        dict<string, string> $parameters,
        bool $absolute = true,
    ): string {
        return $this->urls()
            ->signedRoute($this->router(), 'foo', $parameters, null, $absolute);
    }

    private async function content(string $url): Awaitable<string> {
        return (await $this->get($url))->getContent();
    }

    private function at(string $time): void {
        $this->travelTo(
            new \DateTimeImmutable($time, new \DateTimeZone('UTC')),
        );
    }

    public async function testSigningUrl(): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(dict['id' => '1']);
        $response = await $this->get($url);
        self::assertSame('valid', $response->getContent());
        self::assertTrue($response->baseRequest?->query('signature') is string);
    }

    public async function testSigningUrlWithCustomRouteSlug(): Awaitable<void> {
        $urls = $this->urls();
        $this->router()
            ->get(
                '/foo/{post:slug}',
                async $request ==> Response::json(dict[
                    'slug' => $request->route()?->parameter('post'),
                    'valid' => $request->hasValidSignature($urls)
                        ? 'valid'
                        : 'invalid',
                ]),
            )
            ->name('foo');

        $url = $this->sign(dict['post' => 'routable-slug']);
        $response = await $this->get($url);
        $response->assertJson(dict[
            'valid' => 'valid',
            'slug' => 'routable-slug',
        ]);
        self::assertSame(
            'routable-slug',
            $response->baseRequest?->route()?->parameter('post'),
        );
    }

    public async function testSigningUrlWithPercentSignInRouteSlug(
    ): Awaitable<void> {
        $urls = $this->urls();
        $this->router()
            ->get(
                '/foo/{post:slug}',
                async $request ==> Response::json(dict[
                    'slug' => $request->route()?->parameter('post'),
                    'valid' => $request->hasValidSignature($urls)
                        ? 'valid'
                        : 'invalid',
                ]),
            )
            ->name('foo');

        // The percent sign has to be escaped in the generated URL.
        // Otherwise the router decodes "%66" back into an "f" when matching
        // the URL and binds a different model than the one the URL was
        // generated for...
        $url = $this->sign(dict['post' => '%66oo']);
        self::assertSame('/foo/%2566oo', \parse_url($url, \PHP_URL_PATH));

        $response = await $this->get($url);
        $response->assertJson(dict['valid' => 'valid', 'slug' => '%66oo']);
        self::assertSame(
            '%66oo',
            $response->baseRequest?->route()?->parameter('post'),
        );
    }

    public async function testTemporarySignedUrls(): Awaitable<void> {
        $this->fooRoute();

        $this->at('2018-01-01 00:00:00');
        $url = $this->urls()->temporarySignedRoute(
            $this->router(),
            'foo',
            new \DateTimeImmutable(
                '2018-01-01 00:05:00',
                new \DateTimeZone('UTC'),
            ),
            dict['id' => '1'],
        );
        self::assertSame('valid', await $this->content($url));

        $this->at('2018-01-01 00:10:00');
        self::assertSame('invalid', await $this->content($url));
    }

    public function testTemporarySignedUrlsWithExpiresParameter(): void {
        $this->fooRoute();

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->urls()->temporarySignedRoute(
                $this->router(),
                'foo',
                300,
                dict['id' => '1', 'expires' => '253402300799'],
            ),
            '"Expires" is a reserved parameter when generating signed routes. Please rename your route parameter.',
        );
    }

    public async function testSignedUrlWithUrlWithoutSignatureParameter(
    ): Awaitable<void> {
        $this->fooRoute();

        self::assertSame('invalid', await $this->content('/foo/1'));
    }

    public async function testSignedUrlWithEmptyStringParameter(
    ): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(dict['id' => '1', 'param' => '']);
        self::assertSame('valid', await $this->content($url));
    }

    public async function testSignedUrlWithMultipleParameters(
    ): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(
            dict['id' => '1', 'param1' => 'value1', 'param2' => 'value2'],
        );
        self::assertSame('valid', await $this->content($url));
    }

    public async function testSignedUrlWithSignatureTextInKeyOrValue(
    ): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(
            dict['id' => '1', 'custom-signature' => 'signature=value'],
        );
        self::assertSame('valid', await $this->content($url));
    }

    public async function testSignedUrlWithAppendedNullParameterInvalid(
    ): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(dict['id' => '1']);
        self::assertSame('invalid', await $this->content($url.'&appended'));
    }

    public async function testSignedUrlFallsBackToQueryStringWhenVaporRawQueryStringIsAbsent(
    ): Awaitable<void> {
        $this->fooRoute();

        $url = $this->sign(dict['id' => '1']);
        self::assertSame('valid', await $this->content($url));
    }

    public async function testSignedUrlParametersParsedCorrectly(
    ): Awaitable<void> {
        $urls = $this->urls();
        $this->fooRoute(
            $request ==> $request->hasValidSignature($urls) &&
                (int)($request->route()?->parameter('id') as ?string) === 1 &&
                $request->has('paramEmptyString') &&
                $request->query('paramWithValue') === 'value',
        );

        $url = $this->sign(dict[
            'id' => '1',
            'paramEmptyString' => '',
            'paramWithValue' => 'value',
        ]);
        self::assertSame('valid', await $this->content($url));
    }

    public async function testExceptedParametersCanBeAddedInAnyOrder(
    ): Awaitable<void> {
        $urls = $this->urls();
        $this->fooRoute(
            $request ==> $request->hasValidSignatureWhileIgnoring(
                $urls,
                keyset['one', 'two', 'three'],
            ),
        );

        $url = $this->sign(dict['id' => '1', 'bar' => 'baz']);

        self::assertSame(
            'valid',
            await $this->content($url.'&one=value&two=another-value'),
        );
        self::assertSame(
            'valid',
            await $this->content($url.'&two=value&one=&three'),
        );
    }

    public async function testUnusualExceptedParametersWorksAsExpected(
    ): Awaitable<void> {
        $this->withoutExceptionHandling();
        $urls = $this->urls();
        $ignored = new Ref(keyset['']);
        $this->fooRoute(
            $request ==> $request->hasValidSignatureWhileIgnoring(
                $urls,
                $ignored->value,
            ),
        );

        $url = $this->sign(dict['id' => '1', 'bar' => 'baz']);
        self::assertSame('valid', await $this->content($url));
    }

    public async function testExceptedParameterCanBeAPrefixOrSuffixOfAnotherParameter(
    ): Awaitable<void> {
        $urls = $this->urls();
        $this->fooRoute(
            $request ==> $request->hasValidSignatureWhileIgnoring(
                $urls,
                keyset['pre', 'fix'],
            ),
        );

        $url = $this->sign(
            dict['id' => '1', 'prefix' => 'value', 'suffix' => 'value'],
        );
        self::assertSame(
            'valid',
            await $this->content($url.'&pre=fix&fix=suff'),
        );
    }

    public async function testSignedMiddleware(): Awaitable<void> {
        $signed = new ValidateSignature($this->urls());
        $this->fooRoute()->middleware(vec[$signed->absolute()]);

        $this->at('2018-01-01 00:00:00');
        $url = $this->urls()
            ->temporarySignedRoute(
                $this->router(),
                'foo',
                300,
                dict['id' => '1'],
            );
        self::assertSame('valid', await $this->content($url));
    }

    public async function testSignedMiddlewareWithInvalidUrl(
    ): Awaitable<void> {
        $signed = new ValidateSignature($this->urls());
        $this->fooRoute()->middleware(vec[$signed->absolute()]);

        $this->at('2018-01-01 00:00:00');
        $url = $this->urls()
            ->temporarySignedRoute(
                $this->router(),
                'foo',
                300,
                dict['id' => '1'],
            );
        $this->at('2018-01-01 00:10:00');

        (await $this->get($url))->assertStatus(403);
    }

    public async function testSignedMiddlewareWithRelativePath(
    ): Awaitable<void> {
        $urls = $this->urls();
        $signed = new ValidateSignature($urls);
        $this->router()
            ->get(
                '/foo/relative',
                async $request ==> new Response(
                    $request->hasValidSignature($urls, false)
                        ? 'valid'
                        : 'invalid',
                ),
            )
            ->name('foo')
            ->middleware(vec[$signed->relative()]);

        $url = 'https://fake.test'.$this->sign(dict[], false);
        self::assertSame('valid', await $this->content($url));

        (await $this->get('/foo/relative'))->assertStatus(403);
    }

    public async function testSignedMiddlewareIgnoringParameter(
    ): Awaitable<void> {
        $urls = $this->urls();
        $signed = new ValidateSignature($urls);
        $this->router()
            ->get('/foo/{id}', async $_ ==> new Response(''))
            ->name('foo')
            ->middleware(vec[$signed->relative()]);

        $url = $this->sign(dict['id' => '1']).'&ignore=me';
        $request = Request::create($url);

        try {
            await $signed->handle(
                $request,
                async $request ==> {
                    self::assertTrue(
                        $request->hasValidSignatureWhileIgnoring(
                            $urls,
                            keyset['ignore'],
                        ),
                    );
                    return new Response('');
                },
                true,
                keyset['ignore'],
            );
        } catch (InvalidSignatureException $exception) {
            self::fail($exception->getMessage());
        }
    }

    public async function testSignedMiddlewareIgnoringParameterViaArgumentsWithRelative(
    ): Awaitable<void> {
        $signed = new ValidateSignature($this->urls());
        $this->router()
            ->get('/foo/{id}', async $_ ==> new Response(''))
            ->name('foo')
            ->middleware(vec[$signed->relative(keyset['ignore'])]);

        self::assertNotEmpty(
            'https://fake.test'.
            $this->sign(dict['id' => '1', 'ignore' => 'me'], false),
        );

        (await $this->get('/foo/1'))->assertStatus(403);
    }

    public async function testSignedMiddlewareCanGloballyIgnoreParameters(
    ): Awaitable<void> {
        ValidateSignature::except(keyset['globally_ignore']);

        $urls = $this->urls();
        $signed = new ValidateSignature($urls);
        $this->router()
            ->get('/foo/{id}', async $_ ==> new Response(''))
            ->name('foo')
            ->middleware(vec[$signed->relative()]);

        $url = $this->sign(dict['id' => '1']).'&globally_ignore=me';
        $request = Request::create($url);

        try {
            await $signed->handle(
                $request,
                async $request ==> {
                    self::assertTrue(
                        $request->hasValidSignatureWhileIgnoring(
                            $urls,
                            keyset['globally_ignore'],
                        ),
                    );
                    return new Response('');
                },
                true,
                keyset['ignore'],
            );
        } catch (InvalidSignatureException $exception) {
            self::fail($exception->getMessage());
        }
    }

    public async function testSignedMiddlewareIgnoringParameterViaArgumentsWithoutRelative(
    ): Awaitable<void> {
        $signed = new ValidateSignature($this->urls());
        $this->router()
            ->get('/foo/{id}', async $_ ==> new Response(''))
            ->name('foo')
            ->middleware(vec[$signed->absolute(keyset['ignore'])]);

        self::assertNotEmpty(
            'https://fake.test'.
            $this->sign(dict['id' => '1', 'ignore' => 'me'], false),
        );

        (await $this->get('/foo/1'))->assertStatus(403);
    }

    public async function testSignedMiddlewareIgnoringParameterViaClassAndArguments(
    ): Awaitable<void> {
        $signed = new ValidateSignature($this->urls());
        $this->router()
            ->get('/foo/{id}', async $_ ==> new Response(''))
            ->name('foo')
            ->middleware(vec[$signed->relative(keyset['ignore', 'test'])]);

        self::assertNotEmpty(
            'https://fake.test'.
            $this->sign(
                dict['id' => '1', 'ignore' => 'me', 'test' => 'bar'],
                false,
            ),
        );

        (await $this->get('/foo/1'))->assertStatus(403);
    }

    public async function testUrlsSignedByPreviousAppKeysAreValidWhenAddedAsPreviousKeys(
    ): Awaitable<void> {
        $this->fooRoute();
        $keys = new Ref(vec['oldest-key']);
        $this->urls()->setKeyResolver(() ==> $keys->value);

        $oldestUrl = $this->sign(dict['id' => '1']);

        $keys->value = vec['old-key'];
        $oldUrl = $this->sign(dict['id' => '1']);

        $keys->value = vec['new-key'];
        $newUrl = $this->sign(dict['id' => '1']);

        self::assertSame('invalid', await $this->content($oldestUrl));
        self::assertSame('invalid', await $this->content($oldUrl));
        self::assertSame('valid', await $this->content($newUrl));

        $keys->value = vec['new-key', 'old-key', 'oldest-key'];

        self::assertSame('valid', await $this->content($oldestUrl));
        self::assertSame('valid', await $this->content($oldUrl));
        self::assertSame('valid', await $this->content($newUrl));
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_url_signing_test(): Awaitable<void> {
    await (new UrlSigningTest())->run();
}
