namespace Hacklar\Test\Laravel\Http;

use namespace HH\Lib\IO;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Client\{
    ConnectionException,
    Factory,
    Request,
    RequestException,
    Response,
    StrayRequestException,
};
use type Illuminate\Support\Fluent;

/**
 * Port of the fake-transport parts of laravel/framework
 * tests/Http/HttpClientTest.php.
 *
 * Hack differences:
 * - Requests return an Awaitable, which the tests await; async() records
 *   the Awaitable as the promise rather than switching to Guzzle promises.
 * - Options are a typed shape of the Guzzle options the client supports,
 *   so getOptions() lists those (allow_redirects and headers always, the
 *   rest when set) rather than Laravel's Guzzle defaults (crypto_method,
 *   http_errors, ...).
 * - resource() returns an HSL read handle in place of a PHP stream, and
 *   sink() takes a path or an HSL write handle.
 * - Response arrays are read with json() / offsetGet(), as Hack objects
 *   have no array access.
 * - A pending request is created by the factory; its constructor takes the
 *   transport, not the factory.
 * - Too many redirects throw ConnectionException from the client's own
 *   redirect handling, as Laravel converts Guzzle's
 *   TooManyRedirectsException.
 *
 * Left out:
 * - Guzzle and PSR-7 specifics: PSR-7 stream bodies, buildClient(),
 *   toPsrRequest()/toPsrResponse(), transfer stats, handler stacks and
 *   setClient() with a Guzzle client (the transport here is a
 *   Hacklar\HttpClient).
 * - Macros (Macroable is not ported) and the VarDumper-based dump tests,
 *   whose output Hack's var_dump does not match.
 * - The rest of the file (retries, pools, batches, multipart, events,
 *   exceptions and status helpers) is covered by tests/http_client_*.hack
 *   and tests/client.hack, which predate this port.
 */
final class HttpClientTest extends TestCase {
    private Factory $factory;

    public function __construct() {
        $this->factory = new Factory();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->factory = new Factory();
    }

    public async function testStubbedResponsesAreReturnedAfterFaking(
    ): Awaitable<void> {
        $this->factory->fake();

        $response = await $this->factory
            ->post('http://laravel.com/test-missing-page');

        self::assertTrue($response->ok());
    }

    public async function testCreatedRequest(): Awaitable<void> {
        $this->factory->fake(dict[
            'vapor.laravel.com' => Factory::response('', 201),
            'forge.laravel.com' => Factory::response('', 200),
        ]);

        $response = await $this->factory->post('http://vapor.laravel.com');
        self::assertTrue($response->created());

        $response = await $this->factory->post('http://forge.laravel.com');
        self::assertFalse($response->created());
    }

    public async function testResponseObjectIsTappable(): Awaitable<void> {
        $bar = new \HH\Lib\Ref<mixed>(null);
        $this->factory->fake(dict[
            '*' => Factory::response(dict['result' => dict['foo' => 'bar']]),
        ]);

        (await $this->factory->get('http://foo.com/api'))
            ->tap((Response $response) ==> {
                $bar->value = $response->json('result.foo');
            });

        self::assertSame('bar', $bar->value);
    }

    public async function testResponseCanBeReturnedAsResource(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(dict['result' => dict['foo' => 'bar']]),
        ]);

        $response = await $this->factory->get('http://foo.com/api');

        self::assertInstanceOf(IO\ReadHandle::class, $response->resource());
        self::assertSame(
            '{"result":{"foo":"bar"}}',
            await $response->resource()->readAllAsync(),
        );
    }

    public async function testResponseCanBeReturnedAsCollection(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(dict['result' => dict['foo' => 'bar']]),
        ]);

        $response = await $this->factory->get('http://foo.com/api');

        self::assertEquals(
            dict['result' => dict['foo' => 'bar']],
            $response->collect()->all(),
        );
        self::assertEquals(
            dict['foo' => 'bar'],
            $response->collect('result')->all(),
        );
        self::assertEquals(
            dict[0 => 'bar'],
            $response->collect('result.foo')->all(),
        );
        self::assertEquals(dict[], $response->collect('missing_key')->all());
    }

    public async function testResponseCanBeReturnedAsFluent(): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(dict['result' => dict['foo' => 'bar']]),
        ]);

        $response = await $this->factory->get('http://foo.com/api');

        self::assertInstanceOf(Fluent::class, $response->fluent());
        self::assertEquals(
            dict['result' => dict['foo' => 'bar']],
            $response->fluent()->toArray(),
        );
        self::assertEquals(
            dict['foo' => 'bar'],
            $response->fluent('result')->toArray(),
        );
        self::assertEquals(dict[], $response->fluent('missing_key')->toArray());
    }

    public async function testItCanSendToken(): Awaitable<void> {
        $this->factory->fake();

        await $this->factory->withToken('token')->post('http://foo.com/json');

        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/json' &&
                $request->hasHeader('Authorization', 'Bearer token'),
        );
    }

    public async function testItCanSendTokenWithCustomType(): Awaitable<void> {
        $this->factory->fake();

        await $this->factory
            ->withToken('token', 'Token')
            ->post('http://foo.com/json');

        $this->factory->assertSent(
            ($request, $_) ==>
                $request->hasHeader('Authorization', 'Token token'),
        );
    }

    public async function testRequestUriMethod(): Awaitable<void> {
        $this->factory->fake();

        await $this->factory->get('http://foo.com/get?foo=bar&page=1');

        $this->factory->assertSent(
            ($request, $_) ==> $request->uri()->value() ===
                'http://foo.com/get?foo=bar&page=1',
        );
    }

    public async function testSinkToFile(): Awaitable<void> {
        $this->factory->fakeSequence()->push('abc123');

        $destination = \sys_get_temp_dir().
            '/hacklar-sunk-'.
            \bin2hex(\random_bytes(6)).
            '.txt';

        await $this->factory
            ->withOptions(shape('sink' => $destination))
            ->get('https://example.com');

        self::assertFileExists($destination);
        self::assertSame('abc123', \file_get_contents($destination));

        \unlink($destination);
    }

    public async function testSinkToResource(): Awaitable<void> {
        $this->factory->fakeSequence()->push('abc123');

        $handle = new IO\MemoryHandle();

        await $this->factory->sink($handle)->get('https://example.com');

        $handle->seek(0);
        self::assertSame('abc123', await $handle->readAllAsync());
    }

    public async function testSinkWhenStubbedByPath(): Awaitable<void> {
        $this->factory->fake(dict[
            'foo.com/*' => Factory::response(dict['page' => 'foo']),
        ]);

        $handle = new IO\MemoryHandle();

        await $this->factory->sink($handle)->get('http://foo.com/test');

        $handle->seek(0);
        self::assertSame(
            \json_encode(dict['page' => 'foo']),
            await $handle->readAllAsync(),
        );
    }

    public async function testRequestsCanBeAsync(): Awaitable<void> {
        $this->factory->fake();
        $request = $this->factory->createPendingRequest();

        $promise = $request->async()->get('http://foo.com');
        $response = await $promise;

        $recorded = $request->getPromise();
        invariant($recorded is nonnull, 'The promise is recorded.');
        self::assertSame($response, await $recorded);
        self::assertTrue($response->ok());
    }

    public async function testClientCanBeSet(): Awaitable<void> {
        $request = $this->factory->createPendingRequest();
        $request->setClient(new \Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 200, 'body' => 'from the client'),
        ));

        self::assertSame(
            'from the client',
            (await $request->get('https://example.com'))->body(),
        );
    }

    public function testRequestsCanReplaceOptions(): void {
        $request = $this->factory->createPendingRequest();

        $request = $request->withOptions(shape('connect_timeout' => 10));

        self::assertSame(10, $request->getOptions()['connect_timeout'] ?? null);

        $request = $request->withOptions(shape('connect_timeout' => 20));

        self::assertSame(20, $request->getOptions()['connect_timeout'] ?? null);
    }

    public async function testGlobalConfigurationCanBeDisabledForRequestsCreatedWithinCallback(
    ): Awaitable<void> {
        $this->factory->fake();
        $this->factory
            ->globalOptions(shape('headers' => dict['X-Option' => 'v4']));
        $this->factory->globalRequestMiddleware(
            $request ==> $request->withHeader('X-Global', 'Foo'),
        );

        $request = $this->factory->withoutGlobalConfiguration(
            () ==> $this->factory->createPendingRequest(),
        );
        await $request->get('http://laravel.com/agent');

        await $this->factory
            ->createPendingRequest()
            ->get('http://laravel.com/global');

        self::assertArrayNotHasKey(
            'x-option',
            $request->getOptions()['headers'] ?? dict[],
        );
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://laravel.com/agent' &&
                !$request->hasHeader('X-Global'),
        );
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'http://laravel.com/global' &&
                $request->hasHeader('X-Global'),
        );
    }

    public function testGlobalConfigurationIsRestoredAfterWithoutGlobalConfigurationCallback(
    ): void {
        $middleware = (
            Request $request,
            \Illuminate\Http\Client\ClientRequestHandler $next,
        ) ==> $next($request);

        $this->factory
            ->globalOptions(shape('headers' => dict['X-Option' => 'v4']));
        $this->factory->globalMiddleware($middleware);

        try {
            $this->factory->withoutGlobalConfiguration(() ==> {
                throw new \Exception('boom');
            });
        } catch (\Exception $_) {
            //
        }

        self::assertSame(
            'v4',
            (
                $this->factory
                    ->createPendingRequest()
                    ->getOptions()['headers'] ??
                dict[]
            )['x-option'] ??
                null,
        );
        self::assertSame(
            vec[$middleware],
            $this->factory->getGlobalMiddleware(),
        );
    }

    public function testFailedRequest(): void {
        $requestException = Factory::failedRequest(
            dict['code' => 'not_found'],
            404,
            dict['X-RateLimit-Remaining' => '199'],
        );

        self::assertInstanceOf(RequestException::class, $requestException);
        self::assertEqualsCanonicalizing(
            dict['code' => 'not_found'],
            $requestException->response->json(),
        );
        self::assertEquals(404, $requestException->response->status());
        self::assertEquals(
            '199',
            $requestException->response->header('X-RateLimit-Remaining'),
        );
    }

    public async function testTooManyRedirectsWithFakedRedirectChain(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '1.example.com' => Factory::response(
                null,
                301,
                dict['Location' => 'https://2.example.com'],
            ),
            '2.example.com' => Factory::response(
                null,
                301,
                dict['Location' => 'https://3.example.com'],
            ),
            '3.example.com' => Factory::response('', 200),
        ]);

        await self::assertThrowsAsync(
            ConnectionException::class,
            () ==>
                $this->factory->maxRedirects(1)->get('https://1.example.com'),
        );
    }

    public async function testFakedRedirectChainIsFollowed(): Awaitable<void> {
        $this->factory->fake(dict[
            '1.example.com' => Factory::response(
                null,
                302,
                dict['Location' => 'https://2.example.com/landing'],
            ),
            '2.example.com/*' => Factory::response('landed', 200),
        ]);

        $response = await $this->factory
            ->withToken('secret')
            ->post('https://1.example.com', dict['name' => 'Taylor']);

        self::assertSame('landed', $response->body());
        self::assertSame(
            'https://2.example.com/landing',
            $response->effectiveUri(),
        );
        $this->factory->assertSentInOrder(vec[
            (Request $request, ?Response $_) ==>
                $request->method() === 'POST' &&
                $request->hasHeader('Authorization'),
            (Request $request, ?Response $_) ==> $request->method() === 'GET' &&
                $request->url() === 'https://2.example.com/landing' &&
                !$request->hasHeader('Authorization') &&
                $request->body() === '',
        ]);
    }

    public async function testRedirectsAreNotFollowedWithoutRedirecting(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '1.example.com' => Factory::response(
                null,
                302,
                dict['Location' => 'https://2.example.com'],
            ),
        ]);

        $response = await $this->factory
            ->withoutRedirecting()
            ->get('https://1.example.com');

        self::assertTrue($response->found());
        $this->factory->assertSentCount(1);
    }

    public async function testItCanEnforceFaking(): Awaitable<void> {
        $this->factory->preventStrayRequests();
        $this->factory->fake(dict[
            'https://vapor.laravel.com' => Factory::response('ok', 200),
        ]);
        $this->factory->fake(dict[
            'https://forge.laravel.com' => Factory::response('ok', 200),
        ]);

        $responses = vec[];
        $responses[] =
            (await $this->factory->get('https://vapor.laravel.com'))->body();
        $responses[] =
            (await $this->factory->get('https://forge.laravel.com'))->body();
        self::assertSame(vec['ok', 'ok'], $responses);

        await self::assertThrowsAsync(
            StrayRequestException::class,
            () ==> $this->factory->get('https://laravel.com'),
        );
    }

    public async function testRequestExceptionIsThrownIfTheThrowIfClosureOnThePendingRequestReturnsTrue(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(vec['error'], 403),
        ]);

        $exception = null;
        $hitThrowCallback = new \HH\Lib\Ref(false);

        try {
            await $this->factory
                ->throwIf(
                    (Response $response) ==> {
                        self::assertSame(403, $response->status());
                        return true;
                    },
                    ($response, $e) ==> {
                        self::assertSame(403, $response->status());
                        self::assertInstanceOf(RequestException::class, $e);
                        $hitThrowCallback->value = true;
                    },
                )
                ->get('http://foo.com/get');
        } catch (RequestException $e) {
            $exception = $e;
        }

        self::assertNotNull($exception);
        self::assertTrue($hitThrowCallback->value);
    }

    public async function testRequestExceptionIsNotThrownIfTheThrowIfClosureOnThePendingRequestReturnsFalse(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(vec['error'], 403),
        ]);

        $hitThrowCallback = new \HH\Lib\Ref(false);

        $response = await $this->factory
            ->throwIf(
                (Response $response) ==> {
                    self::assertSame(403, $response->status());
                    return false;
                },
                ($_response, $_e) ==> {
                    $hitThrowCallback->value = true;
                },
            )
            ->get('http://foo.com/get');

        self::assertSame(403, $response->status());
        self::assertFalse($hitThrowCallback->value);
    }

    public function testPreventingStrayRequests(): void {
        self::assertFalse($this->factory->preventingStrayRequests());

        $this->factory->preventStrayRequests();

        self::assertTrue($this->factory->preventingStrayRequests());
    }

    public function testAllowingStrayRequestUrls(): void {
        self::assertFalse($this->factory->preventingStrayRequests());
        self::assertTrue($this->factory->isAllowedRequestUrl('127.0.0.1'));

        $this->factory->preventStrayRequests();
        self::assertFalse($this->factory->isAllowedRequestUrl('127.0.0.1'));
        $this->factory->allowStrayRequests(vec['127.0.0.1']);

        self::assertTrue($this->factory->preventingStrayRequests());
        self::assertTrue($this->factory->isAllowedRequestUrl('127.0.0.1'));
    }

    public function testPendingRequestStrayRequestUrls(): void {
        $request = $this->factory->createPendingRequest();
        self::assertTrue($request->isAllowedRequestUrl('https://laravel.com'));

        $request->preventStrayRequests();
        self::assertFalse($request->isAllowedRequestUrl('https://laravel.com'));

        $request->allowStrayRequests(vec['https://laravel.*']);
        self::assertTrue($request->isAllowedRequestUrl('https://laravel.com'));
    }

    public async function testPendingRequestStubs(): Awaitable<void> {
        $request = $this->factory
            ->createPendingRequest()
            ->stub(vec[
                async (Request $request) ==>
                    $request->url() === 'https://stubbed.test'
                        ? Factory::response('stubbed')
                        : null,
            ])
            ->preventStrayRequests();

        self::assertSame(
            'stubbed',
            (await $request->get('https://stubbed.test'))->body(),
        );
        await self::assertThrowsAsync(
            StrayRequestException::class,
            () ==> $request->get('https://other.test'),
        );
    }

    public function testItCanSetAllowMaxRedirects(): void {
        $request = $this->factory->createPendingRequest();

        $request = $request->withOptions(
            shape('allow_redirects' => shape('max' => 5)),
        );

        self::assertEquals(
            shape('max' => 5),
            $request->getOptions()['allow_redirects'] ?? null,
        );

        $request = $request->maxRedirects(10);

        self::assertEquals(
            shape('max' => 10),
            $request->getOptions()['allow_redirects'] ?? null,
        );
    }

    public function testTransportOptions(): void {
        $request = $this->factory
            ->createPendingRequest()
            ->withoutVerifying()
            ->connectTimeout(3)
            ->withDigestAuth('taylor', 'secret');

        $options = $request->getOptions();
        self::assertFalse($options['verify'] ?? true);
        self::assertSame(3, $options['connect_timeout'] ?? null);
        self::assertSame(
            vec['taylor', 'secret', 'digest'],
            $options['auth'] ?? null,
        );
        $merged = $request->mergeOptions(shape('connect_timeout' => 10));
        self::assertSame(10, $merged['connect_timeout'] ?? null);
        self::assertFalse($merged['verify'] ?? true);
        self::assertSame(3, $request->getOptions()['connect_timeout'] ?? null);
    }

    public async function testItCanSubstituteUrlParams(): Awaitable<void> {
        $this->factory->fake();

        await $this->factory
            ->withUrlParameters(dict[
                'endpoint' => 'https://laravel.com',
                'page' => 'docs',
                'version' => '9.x',
                'thing' => 'validation',
            ])
            ->get('{+endpoint}/{page}/{version}/{thing}');

        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'https://laravel.com/docs/9.x/validation',
        );
    }

    public async function testRequestAttributesAreGivenToMiddleware(
    ): Awaitable<void> {
        $this->factory->fake();
        $seen = new \HH\Lib\Ref<dict<arraykey, mixed>>(dict[]);

        await $this->factory
            ->withAttributes(dict['tags' => vec['a']])
            ->withAttributes(dict['tags' => vec['b'], 'name' => 'x'])
            ->beforeSending(($request, $_) ==> {
                $seen->value = $request->attributes();
                return null;
            })
            ->get('https://laravel.com');

        self::assertEquals(
            dict['tags' => dict[0 => 'a', 1 => 'b'], 'name' => 'x'],
            $seen->value,
        );
    }
}

<<__EntryPoint>>
async function laravel_http_client_test(): Awaitable<void> {
    await (new HttpClientTest())->run();
}
