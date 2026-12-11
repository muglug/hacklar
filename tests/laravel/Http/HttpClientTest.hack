namespace Hacklar\Test\Laravel\Http;

use namespace HH\Lib\IO;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Client\{
    ConnectionException,
    Factory,
    HttpExchangePredicate,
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
 * - Headers are typed as a string or a list of strings (one value per
 *   name on the transport), and withHeaders() replaces a header rather
 *   than merging values; query parameters are dict<string, string>.
 * - The fake's assertions fail with an InvariantException rather than
 *   PHPUnit's AssertionFailedError.
 * - withCookies() takes a cookie domain, not a URL.
 * - GET request data is parsed back from the sent URL, so
 *   testGetWithArrayQueryParamEncodes checks the encoded URL only.
 *
 * Left out:
 * - Scalar, null, float and Stringable header, query, form and multipart
 *   values, and their serialization and rejection (PHP-only mixed types
 *   the typed headers and query rule out): testFakeResponseHeaderValuesAreSerialized,
 *   testFakeResponseHeaderValuesNormalizeNonFiniteFloats,
 *   testInvalidFakeResponseHeaderValuesAreRejected,
 *   testQueryParametersNormalizeNonFiniteFloats,
 *   testFormParamsNormalizeNonFiniteFloats, testCanSendJsonDataWithStringable,
 *   testHeaderValuesAreSerialized, testInvalidHeaderValuesAreRejected,
 *   testHeaderValuesProvidedThroughOptionsAreSerialized,
 *   testAttachHeaderValuesAreSerialized, testMultipartHeaderValuesAreSerialized,
 *   testInvalidMultipartHeaderValuesAreRejected,
 *   testMultipartContentsNormalizeNonFiniteFloats,
 *   testFailedRequestHeaderValuesNormalizeNonFiniteFloats,
 *   testWithArrayQueryParameters, testWithStringableQueryParameters,
 *   testWithArrayStringableQueryParameters, testGetWithArrayableQueryParam,
 *   testGetWithStringQueryParam, testCanSendArrayableFormData,
 *   testCanSendJsonSerializableData,
 *   testPrefersJsonSerializableOverArrayableData,
 *   testCanConfirmManyHeadersUsingAString, testItMergesMultipleHeaders,
 *   testCanConfirmSingleArrayHeader.
 * - Guzzle and PSR-7 specifics: PSR-7 stream and resource bodies,
 *   buildClient(), toPsrRequest()/toPsrResponse(), transfer stats, handler
 *   stacks, Guzzle exception conversion, setClient() with a Guzzle client
 *   and response subclasses through newResponse() (the transport here is a
 *   Hacklar\HttpClient): testFakeResponseSupportsPsr7StreamBody,
 *   testFakeResponseSupportsResourceBody, testFakeResponseRejectsUnsupportedBody,
 *   testFakeResponseRejectsNonStreamResourceBody, testSendStreamRequestBody,
 *   testContentTypeHeadersAreCheckedCaseInsensitively,
 *   testStreamingResponseExceptionMessageIsNotSummarizedWhenBodyIsNotSeekable,
 *   testClientCanBeUsedExternally,
 *   testTheTransferStatsAreCalledSafelyWhenFakingTheRequest,
 *   testTransferStatsArePresentWhenFakingTheRequestUsingAPromiseResponse,
 *   testPendingRequestIsReleasedWithoutGarbageCollectionAfterThrow,
 *   testClonedClientsWorkSuccessfullyWithTheRequestObject,
 *   testSslCertificateErrorsConvertedToConnectionException,
 *   testConnectExceptionIsConvertedToConnectionExceptionEvenWhenWithoutFactory,
 *   testRequestExceptionWithoutResponseIsConvertedToConnectionExceptionEvenWhenWithoutFactory,
 *   testRequestExceptionWithResponseIsConvertedToConnectionExceptionEvenWhenWithoutFactory,
 *   testTooManyRedirectsExceptionIsConvertedToConnectionExceptionEvenWhenWithoutFactory,
 *   testTooManyRedirectsExceptionConvertedToConnectionException,
 *   testNetworkExceptionIsConvertedToConnectionException,
 *   testNetworkExceptionInPoolIsConsideredConnectionException,
 *   testItCanAddAuthorizationHeaderIntoRequestUsingBeforeSendingCallback,
 *   testTheTransferStatsAreCustomizable, testTheTransferStatsAreCustomizableOnFake,
 *   testItCanAddGlobalMiddleware, testItReturnsResponse,
 *   testItCanReturnCustomResponseClass, testItCanHaveGlobalDefaultValues,
 *   testItCanCreatePendingRequest, testAfterResponseWithThrows,
 *   testAfterResponseWithAsync, testFakeConnectionExceptionWithinFakeClosure,
 *   testUrlsWithBracesAreNotExpandedWithoutUrlParameters.
 * - Response objects as PHP stdClass (object() decodes to dicts here):
 *   testResponseObjectAsArray, testResponseObjectAsObject.
 * - Macros (Macroable is not ported) and the VarDumper-based dump tests,
 *   whose output Hack's var_dump does not match: testResponseObjectIsMacroable,
 *   testResponseSequenceIsMacroable, testRequestIsMacroable, testCanDump,
 *   testResponseCanDump, testResponseCanDumpWithKey, testResponseCanDumpHeaders.
 * - JSON decoding flags and body() call counting, which need
 *   JSON_BIGINT_AS_STRING and a Response subclass overriding body():
 *   testRespectsDefaultFlags, testJsonDecodingIsCachedWhenFlagsMatch,
 *   testJsonDecodingIsCachedForFalsyPayloads,
 *   testJsonDecodingWithFalsyPayloadRespectsFlags.
 * - Multipart requests, retries, pools, batches and request events, whose
 *   Hack shapes (typed multipart parts, RetryWhen callbacks, awaitable
 *   pools) are exercised by tests/http_client_parity.hack,
 *   tests/http_client_groups.hack, tests/http_client_middleware.hack and
 *   tests/client.hack, which predate this port: testCanSendMultipartData,
 *   testFilesCanBeAttached, testAttachPreservesEmptyContents,
 *   testAttachPreservesFalseyStringContentsAndName,
 *   testCanSendMultipartDataWithSimplifiedParameters,
 *   testCanSendMultipartDataWithBothSimplifiedAndExtendedParameters,
 *   testCanSendMultipartDataWithArrayValues,
 *   testCanSendMultipartDataWithFileAndArrayValues,
 *   testAsyncRequestExceptionsRespectRequestTruncation,
 *   testMultipleRequestsAreSentInThePool,
 *   testMultipleRequestsAreSentInThePoolWithKeys, testMiddlewareRunsInPool,
 *   testPoolConcurrency,
 *   testTheRequestSendingAndResponseReceivedEventsAreFiredWhenARequestIsSent,
 *   testTheRequestSendingAndResponseReceivedEventsAreFiredWhenARequestIsSentAsync,
 *   testTheRequestSendingAndResponseReceivedEventsAreFiredForEveryRetry,
 *   testRequestExceptionIsThrownWhenRetriesExhausted,
 *   testRequestExceptionIsThrownWhenRetriesExhaustedWithBackoffArray,
 *   testRequestExceptionIsThrownWithoutRetriesIfRetryNotNecessary,
 *   testRequestExceptionIsThrownWithoutRetriesIfRetryNotNecessaryWithBackoffArray,
 *   testRequestExceptionIsNotThrownWhenDisabledAndRetriesExhausted,
 *   testRequestExceptionIsNotThrownWhenDisabledAndRetriesExhaustedWithBackoffArray,
 *   testAsyncRequestRetriesWithBackoffArray, testAsyncRequestRetriesWithIntegerTries,
 *   testAsyncRetryCallbackReceivesHttpMethod,
 *   testRequestExceptionIsNotThrownWithoutRetriesIfRetryNotNecessary,
 *   testRequestExceptionIsNotThrownWithoutRetriesIfRetryNotNecessaryWithBackoffArray,
 *   testRequestCanBeModifiedInRetryCallback,
 *   testRequestCanBeModifiedInRetryCallbackWithBackoffArray,
 *   testRetriedMultipartRequestsResendAttachedStreamContents,
 *   testAsyncRetriedMultipartRequestsResendAttachedStreamContents,
 *   testExhaustedRetriesWithAttachedStreamThrowConnectionException,
 *   testExceptionThrownInRetryCallbackWithoutRetrying,
 *   testExceptionThrownInRetryCallbackWithoutRetryingWithBackoffArray,
 *   testRequestsWillBeWaitingSleepMillisecondsReceivedBeforeRetry,
 *   testRequestExceptionReturnedWhenRetriesExhaustedInPool,
 *   testRequestExceptionIsReturnedWithoutRetriesIfRetryNotNecessaryInPool,
 *   testRequestExceptionIsNotReturnedWhenDisabledAndRetriesExhaustedInPool,
 *   testRequestExceptionIsNotReturnedWithoutRetriesIfRetryNotNecessaryInPool,
 *   testRequestCanBeModifiedInRetryCallbackInPool,
 *   testHandleRequestExeptionWithNoResponseInPoolConsideredConnectionException,
 *   testExceptionThrownInRetryCallbackIsReturnedWithoutRetryingInPool,
 *   testExceptionThrowInMiddlewareAllowsRetry,
 *   testRequestsWillBeWaitingSleepMillisecondsReceivedInBackoffArray,
 *   testMiddlewareRunsWhenFaked, testMiddlewareRunsAndCanChangeRequestOnAssertSent,
 *   testRequestExceptionIsNotReturnedIfThePendingRequestIsSetToThrowOnFailureButTheResponseIsSuccessfulInPool,
 *   testRequestExceptionIsReturnedIfThePendingRequestIsSetToThrowOnFailureInPool,
 *   testRequestExceptionIsReturnedIfTheThrowIfOnThePendingRequestIsSetToTrueOnFailureInPool,
 *   testRequestExceptionIsNotReturnedIfTheThrowIfOnThePendingRequestIsSetToFalseOnFailureInPool,
 *   testRequestExceptionIsReturnedIfTheThrowIfClosureOnThePendingRequestReturnsTrueInPool,
 *   testRequestExceptionIsNotReturnedIfTheThrowIfClosureOnThePendingRequestReturnsFalseInPool,
 *   testRequestExceptionIsReturnedWithCallbackIfThePendingRequestIsSetToThrowOnFailureInPool,
 *   testRequestExceptionIsReturnedAfterLastRetryInPool,
 *   testItCanEnforceFakingInThePool, testBatchNoCallbacks, testBatchDefer,
 *   testCannotAddRequestsToInProgressBatch, testBatchBeforeHook,
 *   testBatchProgressHook, testBatchCatchHook,
 *   testBatchCatchHookIsCalledWhenThrowingRequestExceptions,
 *   testBatchThenHookIsCalled, testBatchThenHookIsNotCalled,
 *   testBatchFinallyHookIsCalledWithoutErrors,
 *   testBatchFinallyHookIsCalledWithErrors, testBatchConcurrency.
 */
final class HttpClientTest extends TestCase {
    private Factory $factory;

    public function __construct() {
        $this->factory = new Factory();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->factory = new Factory();
        RequestException::truncate();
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
    private async function assertStatus(
        int $status,
        (function(Response): bool) $check,
    ): Awaitable<void> {
        $this->factory->fake(dict[
            'vapor.laravel.com' => Factory::response('', $status),
            'forge.laravel.com' => Factory::response('', 200),
        ]);
        self::assertTrue(
            $check(await $this->factory->post('http://vapor.laravel.com')),
        );
        self::assertFalse(
            $check(await $this->factory->post('http://forge.laravel.com')),
        );
    }

    public async function testStatusCodeShorthand(): Awaitable<void> {
        $this->factory->fake(dict[
            'forge.laravel.com' => 204,
            'vapor.laravel.com' => 201,
        ]);
        self::assertTrue(
            (
                await $this->factory->post('http://forge.laravel.com')
            )->noContent(),
        );
        self::assertTrue(
            (await $this->factory->post('http://vapor.laravel.com'))->created(),
        );
    }

    public async function testBodyShorthands(): Awaitable<void> {
        $this->factory->fake(dict[
            'google.com' => 'Hello World',
            'github.com' => Factory::response(dict['foo' => 'bar']),
        ]);
        $response = await $this->factory->get('http://google.com');
        self::assertTrue($response->ok());
        self::assertSame('Hello World', $response->body());
        $response = await $this->factory->post('http://github.com');
        self::assertTrue($response->ok());
        self::assertSame('{"foo":"bar"}', $response->body());
        self::assertEquals(dict['foo' => 'bar'], $response->json());
    }

    public async function testAcceptedRequest(): Awaitable<void> {
        await $this->assertStatus(202, $r ==> $r->accepted());
    }

    public async function testMovedPermanentlyRequest(): Awaitable<void> {
        await $this->assertStatus(301, $r ==> $r->movedPermanently());
    }

    public async function testNoContentRequest(): Awaitable<void> {
        await $this->assertStatus(204, $r ==> $r->noContent());
    }

    public async function testFoundRequest(): Awaitable<void> {
        await $this->assertStatus(302, $r ==> $r->found());
    }

    public async function testNotModifiedRequest(): Awaitable<void> {
        await $this->assertStatus(304, $r ==> $r->notModified());
    }

    public async function testBadRequestRequest(): Awaitable<void> {
        await $this->assertStatus(400, $r ==> $r->badRequest());
    }

    public async function testPaymentRequiredRequest(): Awaitable<void> {
        await $this->assertStatus(402, $r ==> $r->paymentRequired());
    }

    public async function testRequestTimeoutRequest(): Awaitable<void> {
        await $this->assertStatus(408, $r ==> $r->requestTimeout());
    }

    public async function testConflictResponseRequest(): Awaitable<void> {
        await $this->assertStatus(409, $r ==> $r->conflict());
    }

    public async function testUnprocessableContentRequest(): Awaitable<void> {
        await $this->assertStatus(422, $r ==> $r->unprocessableContent());
    }

    public async function testUnprocessableEntityRequest(): Awaitable<void> {
        await $this->assertStatus(422, $r ==> $r->unprocessableEntity());
    }

    public async function testTooManyRequestsRequest(): Awaitable<void> {
        await $this->assertStatus(429, $r ==> $r->tooManyRequests());
    }

    public async function testUnauthorizedRequest(): Awaitable<void> {
        await $this->assertStatus(401, $r ==> $r->unauthorized());
    }

    public async function testForbiddenRequest(): Awaitable<void> {
        await $this->assertStatus(403, $r ==> $r->forbidden());
    }

    public async function testNotFoundResponse(): Awaitable<void> {
        await $this->assertStatus(404, $r ==> $r->notFound());
    }

    public async function testResponseBodyCasting(): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => Factory::response(dict['result' => dict['foo' => 'bar']]),
        ]);
        $response = await $this->factory->get('http://foo.com/api');
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
        self::assertSame('{"result":{"foo":"bar"}}', $response->__toString());
        self::assertEquals(dict['foo' => 'bar'], $response->json('result'));
        self::assertSame('bar', $response->json('result.foo'));
        self::assertSame('default', $response->json('missing_key', 'default'));
        self::assertEquals(
            dict['foo' => 'bar'],
            $response->offsetGet('result'),
        );
    }

    public async function testSendRequestBodyAsJsonByDefault(
    ): Awaitable<void> {
        $body = '{"test":"phpunit"}';
        $this->factory->fake(async ($request) ==> {
            self::assertSame($body, $request->body());
            self::assertContains(
                'application/json',
                $request->header('Content-Type'),
            );
            return Factory::response(dict['my' => 'response']);
        });
        await $this->factory
            ->withBody($body)
            ->send('get', 'http://foo.com/api');
        $this->factory->assertSentCount(1);
    }

    public async function testSendRequestBodyWithManyAmpersands(
    ): Awaitable<void> {
        $body = \HH\Lib\Str\repeat('A thousand &. ', 1000);
        $this->factory->fake(async ($request) ==> {
            self::assertSame($body, $request->body());
            self::assertContains(
                'text/plain',
                $request->header('Content-Type'),
            );
            return Factory::response(dict['my' => 'response']);
        });
        await $this->factory
            ->withBody($body, 'text/plain')
            ->send('post', 'http://foo.com/api');
        $this->factory->assertSentCount(1);
    }

    public async function testUrlsCanBeStubbedByPath(): Awaitable<void> {
        $this->factory->fake(dict[
            'foo.com/*' => Factory::response(dict['page' => 'foo']),
            'bar.com/*' => Factory::response(dict['page' => 'bar']),
            '*' => Factory::response(dict['page' => 'fallback']),
        ]);
        self::assertSame(
            'foo',
            (await $this->factory->post('http://foo.com/test'))->offsetGet(
                'page',
            ),
        );
        self::assertSame(
            'bar',
            (await $this->factory->post('http://bar.com/test'))->offsetGet(
                'page',
            ),
        );
        self::assertSame(
            'fallback',
            (await $this->factory->post('http://fallback.com/test'))->offsetGet(
                'page',
            ),
        );
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/test' &&
                $request->hasHeader('Content-Type', 'application/json'),
        );
    }

    public async function testCanSendJsonData(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withHeaders(dict['X-Test-Header' => 'foo'])
            ->post('http://foo.com/json', dict['name' => 'Taylor']);
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/json' &&
                $request->hasHeader('Content-Type', 'application/json') &&
                $request->hasHeader('X-Test-Header', 'foo') &&
                $request->offsetGet('name') === 'Taylor',
        );
    }

    public async function testCanSendFormData(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->asForm()->post('http://foo.com/form', dict[
            'name' => 'Taylor',
            'title' => 'Laravel Developer',
        ]);
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/form' &&
                $request->hasHeader(
                    'Content-Type',
                    'application/x-www-form-urlencoded',
                ) &&
                $request->offsetGet('name') === 'Taylor',
        );
    }

    public async function testCanSendJsonDataWithQueryMethod(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->query('http://foo.com/search', dict['filter' => 'active']);
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/search' &&
                $request->method() === 'QUERY' &&
                $request->hasHeader('Content-Type', 'application/json') &&
                $request->offsetGet('filter') === 'active',
        );
    }

    public async function testCanSendFormDataWithQueryMethod(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->asForm()
            ->query('http://foo.com/search', dict['filter' => 'active']);
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/search' &&
                $request->method() === 'QUERY' &&
                $request->hasHeader(
                    'Content-Type',
                    'application/x-www-form-urlencoded',
                ) &&
                $request->offsetGet('filter') === 'active',
        );
    }

    public async function testCanSendFormDataWithStringableInArrays(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->asForm()->post('http://foo.com/form', dict[
            'posts' => vec[dict['title' => 'Taylor']],
        ]);
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/form' &&
                $request->body() === 'posts%5B0%5D%5Btitle%5D=Taylor',
        );
    }

    public async function testRequestHeadersAreCheckedCaseInsensitively(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withHeaders(dict['foo' => 'Bar'])
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==> $request->hasHeader('Foo') &&
                $request->hasHeader('Foo', 'Bar') &&
                $request->header('Foo') === vec['Bar'],
        );
    }

    public async function testRecordedCallsAreEmptiedWhenFakeIsCalled(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            'http://foo.com/*' => Factory::response(dict['page' => 'foo']),
        ]);
        await $this->factory->get('http://foo.com/test');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/test',
        );
        $this->factory->fake();
        $this->factory->assertNothingSent();
    }

    public async function testSpecificRequestIsNotBeingSent(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->post('http://foo.com/form', dict['name' => 'Taylor']);
        $this->factory->assertNotSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/form' &&
                $request->offsetGet('name') === 'Peter',
        );
    }

    public function testNoRequestIsNotBeingSent(): void {
        $this->factory->fake();
        $this->factory->assertNothingSent();
    }

    public async function testRequestCount(): Awaitable<void> {
        $this->factory->fake();
        $this->factory->assertSentCount(0);
        await $this->factory
            ->post('http://foo.com/form', dict['name' => 'Taylor']);
        $this->factory->assertSentCount(1);
        await $this->factory
            ->post('http://foo.com/form', dict['name' => 'Jim']);
        $this->factory->assertSentCount(2);
    }
    public async function testItCanSendUserAgent(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withUserAgent('Laravel')
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/json' &&
                $request->hasHeader('User-Agent', 'Laravel'),
        );
    }

    public async function testItOnlySendsOneUserAgentHeader(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withUserAgent('Laravel')
            ->withUserAgent('FooBar')
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==> $request->header('User-Agent') === vec['FooBar'],
        );
    }

    public async function testSequenceBuilder(): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => $this->factory
                ->sequence()
                ->push('Ok', 201)
                ->push(dict['fact' => 'Cats are great!'])
                ->pushFile(__DIR__.'/Fixtures/test.txt')
                ->pushStatus(403),
        ]);
        $response = await $this->factory->get('https://example.com');
        self::assertSame('Ok', $response->body());
        self::assertSame(201, $response->status());
        $response = await $this->factory->get('https://example.com');
        self::assertEquals(
            dict['fact' => 'Cats are great!'],
            $response->json(),
        );
        self::assertSame('application/json', $response->header('Content-Type'));
        self::assertSame(200, $response->status());
        $response = await $this->factory->get('https://example.com');
        self::assertSame(
            "This is a story about something that happened long ago when your grandfather was a child.\n",
            \HH\Lib\Str\replace($response->body(), "\r\n", "\n"),
        );
        $response = await $this->factory->get('https://example.com');
        self::assertSame('', $response->body());
        self::assertSame(403, $response->status());
        $thrown = false;
        try {
            await $this->factory->get('https://example.com');
        } catch (\OutOfBoundsException $_) {
            $thrown = true;
        }
        self::assertTrue($thrown);
    }

    public async function testSequenceBuilderCanKeepGoingWhenEmpty(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => $this->factory->sequence()->dontFailWhenEmpty()->push('Ok'),
        ]);
        self::assertSame(
            'Ok',
            (await $this->factory->get('https://laravel.com'))->body(),
        );
        await $this->factory->get('https://laravel.com');
        $this->factory->assertSentCount(2);
    }

    public async function testAssertSequencesAreEmpty(): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => $this->factory->sequence()->push('1')->push('2'),
        ]);
        await $this->factory->get('https://example.com');
        await $this->factory->get('https://example.com');
        $this->factory->assertSequencesAreEmpty();
    }

    public async function testFakeSequence(): Awaitable<void> {
        $this->factory->fakeSequence()->pushStatus(201)->pushStatus(301);
        self::assertSame(
            201,
            (await $this->factory->get('https://example.com'))->status(),
        );
        self::assertSame(
            301,
            (await $this->factory->get('https://example.com'))->status(),
        );
    }

    public async function testWithCookies(): Awaitable<void> {
        $this->factory->fakeSequence()->pushStatus(200);
        $request = $this->factory
            ->createPendingRequest()
            ->withCookies(dict['foo' => 'bar'], 'laravel.com');
        await $request->get('https://laravel.com');
        $this->factory->assertSent(
            ($request, $_) ==> $request->header('Cookie') === vec['foo=bar'],
        );
    }

    public async function testWithQueryParameters(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withQueryParameters(dict['foo' => 'bar'])
            ->get('https://laravel.com');
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'https://laravel.com?foo=bar',
        );
    }

    public async function testWithQueryParametersAllowsAddingMoreOnRequest(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withQueryParameters(dict['foo' => 'bar'])
            ->get('https://laravel.com', dict['baz' => 'qux']);
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'https://laravel.com?foo=bar&baz=qux',
        );
    }

    public async function testWithQueryParametersAllowsOverridingParameterOnRequest(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withQueryParameters(dict['foo' => 'bar', 'baz' => 'baz'])
            ->get('https://laravel.com', dict['baz' => 'qux']);
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'https://laravel.com?foo=bar&baz=qux',
        );
    }

    public async function testGetWithArrayQueryParam(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->get('http://foo.com/get', dict['foo' => 'bar']);
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'http://foo.com/get?foo=bar' &&
                $request->offsetGet('foo') === 'bar',
        );
    }

    public async function testGetWithQuery(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->get('http://foo.com/get?foo=bar&page=1');
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'http://foo.com/get?foo=bar&page=1' &&
                $request->offsetGet('foo') === 'bar' &&
                $request->offsetGet('page') === '1',
        );
    }

    public async function testGetWithQueryWontEncode(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->get('http://foo.com/get?foo;bar;1;5;10&page=1');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() ===
                'http://foo.com/get?foo;bar;1;5;10&page=1' &&
                !$request->offsetExists('foo') &&
                !$request->offsetExists('bar') &&
                $request->offsetGet('page') === '1',
        );
    }

    public async function testGetWithArrayQueryParamOverwrites(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->get(
                'http://foo.com/get?foo=bar&page=1',
                dict['hello' => 'world'],
            );
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->url() === 'http://foo.com/get?hello=world' &&
                $request->offsetGet('hello') === 'world',
        );
    }

    public async function testGetWithArrayQueryParamEncodes(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->get(
                'http://foo.com/get',
                dict['foo;bar; space test' => 'laravel'],
            );
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() ===
                'http://foo.com/get?foo%3Bbar%3B%20space%20test=laravel',
        );
    }

    public async function testWithBaseUrl(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory->baseUrl('http://foo.com/')->get('get');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/get',
        );
        $this->factory->fake();
        await $this->factory
            ->baseUrl('http://foo.com/')
            ->get('http://bar.com/get');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://bar.com/get',
        );
    }

    public async function testCanConfirmManyHeaders(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withHeaders(dict[
                'X-Test-Header' => 'foo',
                'X-Other-Header' => 'bar',
            ])
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'http://foo.com/json' &&
                $request->hasHeaders(dict[
                    'X-Test-Header' => 'foo',
                    'X-Other-Header' => vec['bar'],
                ]),
        );
    }

    public async function testItCanReplaceHeaders(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withHeaders(dict['X-Test-Header' => 'foo'])
            ->replaceHeaders(dict['X-Test-Header' => 'baz'])
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==> $request->header('X-Test-Header') === vec['baz'],
        );
    }

    public async function testItCanReplaceHeadersWhenNoHeadersYetSet(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->createPendingRequest()
            ->replaceHeaders(dict['X-Test-Header' => 'baz'])
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->hasHeaders(dict['X-Test-Header' => vec['baz']]),
        );
    }

    public async function testCanConfirmSingleStringHeader(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->createPendingRequest()
            ->withHeader('X-Test-Header', 'foo')
            ->post('http://foo.com/json');
        $this->factory->assertSent(
            ($request, $_) ==>
                $request->hasHeaders(dict['X-Test-Header' => 'foo']),
        );
    }
    private static function errorBody(string $message): string {
        return \json_encode(
            dict['error' => dict['code' => 403, 'message' => $message]],
        ) as string;
    }

    private static function longError(): string {
        return
            'The Request can not be completed because quota limit was exceeded. Please, check our support team to increase your limit';
    }

    public function testExceptionAccessorOnSuccess(): void {
        self::assertNull(Factory::response()->toException());
    }

    public function testExceptionAccessorOnFailure(): void {
        $response = Factory::response(
            self::errorBody('The Request can not be completed'),
            403,
        );
        self::assertInstanceOf(
            RequestException::class,
            $response->toException(),
        );
    }

    public function testRequestExceptionSummary(): void {
        $exception = new RequestException(Factory::response(
            self::errorBody('The Request can not be completed'),
            403,
        ));
        $exception->report();
        self::assertStringContainsString(
            '{"error":{"code":403,"message":"The Request can not be completed"}}',
            $exception->getMessage(),
        );
    }

    public function testRequestExceptionTruncatedSummary(): void {
        $exception = new RequestException(
            Factory::response(self::errorBody(self::longError()), 403),
        );
        $exception->report();
        self::assertStringContainsString(
            '{"error":{"code":403,"message":"The Request can not be completed because quota limit was exceeded. Please, check our sup (truncated...)',
            $exception->getMessage(),
        );
    }

    public function testRequestExceptionWithoutTruncatedSummary(): void {
        RequestException::dontTruncate();
        $exception = new RequestException(
            Factory::response(self::errorBody(self::longError()), 403),
        );
        $exception->report();
        self::assertStringContainsString(
            self::errorBody(self::longError()),
            $exception->getMessage(),
        );
    }

    public function testRequestExceptionWithCustomTruncatedSummary(): void {
        RequestException::truncateAt(60);
        $exception = new RequestException(
            Factory::response(self::errorBody(self::longError()), 403),
        );
        $exception->report();
        self::assertStringContainsString(
            '{"error":{"code":403,"message":"The Request can not be compl (truncated...)',
            $exception->getMessage(),
        );
    }

    private async function catchRequestException(
        (function(): Awaitable<mixed>) $send,
    ): Awaitable<RequestException> {
        try {
            await $send();
        } catch (RequestException $e) {
            return $e;
        }
        self::fail('RequestException was not thrown.');
    }

    public async function testRequestLevelTruncationLevelOnRequestException(
    ): Awaitable<void> {
        RequestException::truncateAt(60);
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $exception = await $this->catchRequestException(
            () ==> $this->factory
                ->throw()
                ->truncateExceptionsAt(3)
                ->get('http://foo.com/json'),
        );
        $expected =
            "HTTP request returned status code 403:\n[\"e (truncated...)\n";
        self::assertSame($expected, $exception->getMessage());
        $exception->report();
        self::assertSame($expected, $exception->getMessage());
        self::assertEquals(60, RequestException::$truncateAt);
    }

    public async function testNoTruncationOnRequestLevel(): Awaitable<void> {
        RequestException::truncateAt(60);
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $exception = await $this->catchRequestException(
            () ==> $this->factory
                ->throw()
                ->dontTruncateExceptions()
                ->get('http://foo.com/json'),
        );
        $exception->report();
        self::assertStringContainsString(
            "HTTP request returned status code 403:\nHTTP/1.1 403 Forbidden\r\n",
            $exception->getMessage(),
        );
        self::assertStringContainsString(
            "\r\n\r\n[\"error\"]\n",
            $exception->getMessage(),
        );
        self::assertEquals(60, RequestException::$truncateAt);
    }

    public async function testRequestExceptionDoesNotTruncateButRequestDoes(
    ): Awaitable<void> {
        RequestException::dontTruncate();
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $exception = await $this->catchRequestException(
            () ==> $this->factory
                ->throw()
                ->truncateExceptionsAt(3)
                ->get('http://foo.com/json'),
        );
        $exception->report();
        self::assertSame(
            "HTTP request returned status code 403:\n[\"e (truncated...)\n",
            $exception->getMessage(),
        );
        self::assertFalse(RequestException::$truncateAt);
    }

    public function testRequestExceptionEmptyBody(): void {
        $exception = new RequestException(Factory::response('', 403));
        self::assertSame(
            'HTTP request returned status code 403',
            $exception->getMessage(),
        );
    }

    public function testReportingExceptionTwiceDoesNotIncludeSummaryTwice(
    ): void {
        RequestException::dontTruncate();
        $body = self::errorBody('The Request can not be completed');
        $exception = new RequestException(Factory::response($body, 403));
        $exception->report();
        $exception->report();
        self::assertSame(1, \substr_count($exception->getMessage(), $body));
    }

    private async function onErrorStatus(int $status): Awaitable<int> {
        $seen = new \HH\Lib\Ref(0);
        $this->factory->fake(dict[
            'laravel.com' => Factory::response('', $status),
        ]);
        $response = (await $this->factory->get('http://laravel.com'))
            ->onError($response ==> {
                $seen->value = $response->status();
            });
        self::assertSame($status, $response->status());
        return $seen->value;
    }

    public async function testOnErrorDoesntCallClosureOnInformational(
    ): Awaitable<void> {
        self::assertSame(0, await $this->onErrorStatus(101));
    }

    public async function testOnErrorDoesntCallClosureOnSuccess(
    ): Awaitable<void> {
        self::assertSame(0, await $this->onErrorStatus(201));
    }

    public async function testOnErrorDoesntCallClosureOnRedirection(
    ): Awaitable<void> {
        self::assertSame(0, await $this->onErrorStatus(301));
    }

    public async function testOnErrorCallsClosureOnClientError(
    ): Awaitable<void> {
        self::assertSame(401, await $this->onErrorStatus(401));
    }

    public async function testOnErrorCallsClosureOnServerError(
    ): Awaitable<void> {
        self::assertSame(501, await $this->onErrorStatus(501));
    }
    private async function sendExamples(
        vec<int> $order,
    ): Awaitable<vec<string>> {
        $this->factory->fake();
        $urls = vec[
            'http://example.com/1',
            'http://example.com/2',
            'http://example.com/3',
        ];
        foreach ($order as $index)
            await $this->factory->get($urls[$index]);
        return $urls;
    }

    public async function testCanAssertAgainstOrderOfHttpRequestsWithUrlStrings(
    ): Awaitable<void> {
        $urls = await $this->sendExamples(vec[0, 1, 2]);
        $this->factory->assertSentInOrder(vec[$urls[0], $urls[1], $urls[2]]);
    }

    public async function testAssertionsSentOutOfOrderThrowAssertionFailed(
    ): Awaitable<void> {
        $urls = await $this->sendExamples(vec[0, 2, 1]);
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->factory
                ->assertSentInOrder(vec[$urls[0], $urls[1], $urls[2]]),
        );
    }

    public async function testWrongNumberOfRequestsThrowAssertionFailed(
    ): Awaitable<void> {
        $urls = await $this->sendExamples(vec[0, 1]);
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->factory
                ->assertSentInOrder(vec[$urls[0], $urls[1], $urls[2]]),
        );
    }

    public async function testCanAssertAgainstOrderOfHttpRequestsWithCallables(
    ): Awaitable<void> {
        await $this->sendExamples(vec[0, 1, 2]);
        $this->factory->assertSentInOrder(vec[
            (Request $request, $_) ==>
                $request->url() === 'http://example.com/1',
            (Request $request, $_) ==>
                $request->url() === 'http://example.com/2',
            (Request $request, $_) ==>
                $request->url() === 'http://example.com/3',
        ]);
    }

    private async function sendTwoJsonPosts(): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withHeaders(dict['X-Test-Header' => 'foo'])
            ->post('http://foo.com/json', dict['name' => 'Taylor']);
        await $this->factory
            ->withHeaders(dict['X-Test-Header' => 'bar'])
            ->post('http://bar.com/json', dict['name' => 'Taylor']);
    }

    private static function jsonPostTo(
        string $url,
        string $header,
    ): HttpExchangePredicate {
        return ($request, $_) ==> $request->url() === $url &&
            $request->hasHeader('Content-Type', 'application/json') &&
            $request->hasHeader('X-Test-Header', $header) &&
            $request->offsetGet('name') === 'Taylor';
    }

    public async function testCanAssertAgainstOrderOfHttpRequestsWithCallablesAndHeaders(
    ): Awaitable<void> {
        await $this->sendTwoJsonPosts();
        $this->factory->assertSentInOrder(vec[
            self::jsonPostTo('http://foo.com/json', 'foo'),
            self::jsonPostTo('http://bar.com/json', 'bar'),
        ]);
    }

    public async function testCanAssertAgainstOrderOfHttpRequestsWithCallablesAndHeadersFailsCorrectly(
    ): Awaitable<void> {
        await $this->sendTwoJsonPosts();
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->factory->assertSentInOrder(vec[
                self::jsonPostTo('http://bar.com/json', 'bar'),
                self::jsonPostTo('http://foo.com/json', 'foo'),
            ]),
        );
    }
    private static async function throwsRequestException(
        (function(): Awaitable<mixed>) $send,
    ): Awaitable<bool> {
        try {
            await $send();
        } catch (RequestException $_) {
            return true;
        }
        return false;
    }

    private function fakeStatusUrls(): void {
        $this->factory->fake(dict[
            'http://foo.com/api/400' => Factory::response('', 400),
            'http://foo.com/api/408' => Factory::response('', 408),
            'http://foo.com/api/500' => Factory::response('', 500),
            'http://foo.com/api/504' => Factory::response('', 504),
        ]);
    }

    public async function testRequestExceptionIsNotThrownIfThePendingRequestIsSetToThrowOnFailureButTheResponseIsSuccessful(
    ): Awaitable<void> {
        $this->factory
            ->fake(dict['*' => Factory::response(vec['success'], 200)]);
        $response = await $this->factory->throw()->get('http://foo.com/get');
        self::assertSame(200, $response->status());
    }

    public async function testRequestExceptionIsThrownIfThePendingRequestIsSetToThrowOnFailure(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        self::assertTrue(await self::throwsRequestException(
            () ==> $this->factory->throw()->get('http://foo.com/get'),
        ));
    }

    public async function testRequestExceptionIsThrownIfTheThrowIfOnThePendingRequestIsSetToTrueOnFailure(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        self::assertTrue(await self::throwsRequestException(
            () ==> $this->factory->throwIf(true)->get('http://foo.com/get'),
        ));
    }

    public async function testRequestExceptionIsNotThrownIfTheThrowIfOnThePendingRequestIsSetToFalseOnFailure(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $response =
            await $this->factory->throwIf(false)->get('http://foo.com/get');
        self::assertSame(403, $response->status());
    }

    public async function testRequestExceptionIsThrownIfTheThrowUnlessClosureOnThePendingRequestReturnsFalse(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        self::assertTrue(await self::throwsRequestException(
            () ==> $this->factory
                ->createPendingRequest()
                ->throwUnless($response ==> {
                    self::assertSame(403, $response->status());
                    return false;
                })
                ->get('http://foo.com/get'),
        ));
    }

    public async function testRequestExceptionIsNotThrownIfTheThrowUnlessClosureOnThePendingRequestReturnsTrue(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $response = await $this->factory
            ->createPendingRequest()
            ->throwUnless($response ==> $response->status() === 403)
            ->get('http://foo.com/get');
        self::assertSame(403, $response->status());
    }

    public async function testRequestExceptionIsThrownWithCallbackIfThePendingRequestIsSetToThrowOnFailure(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response(vec['error'], 403)]);
        $flag = new \HH\Lib\Ref(false);
        self::assertTrue(await self::throwsRequestException(
            () ==> $this->factory
                ->throw(($_, $_) ==> {
                    $flag->value = true;
                })
                ->get('http://foo.com/get'),
        ));
        self::assertTrue($flag->value);
    }

    public async function testRequestExceptionIsThrownIfTheRequestFails(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==>
                (await $this->factory->get('http://foo.com/api'))->throw(),
        ));
    }

    public async function testRequestExceptionIsThrownWithCallbackIfTheRequestFails(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        $flag = new \HH\Lib\Ref(false);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throw(($_, $_) ==> {
                    $flag->value = true;
                }),
        ));
        self::assertTrue($flag->value);
    }

    public async function testRequestExceptionIsNotThrownIfTheRequestDoesNotFail(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' =>
                Factory::response(dict['result' => dict['foo' => 'bar']], 200),
        ]);
        $response = (await $this->factory->get('http://foo.com/api'))->throw();
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
    }

    public async function testRequestExceptionIsThrowIfConditionIsSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwIf(true),
        ));
    }

    public async function testRequestExceptionIsNotThrownIfConditionIsNotSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' =>
                Factory::response(dict['result' => dict['foo' => 'bar']], 400),
        ]);
        $response =
            (await $this->factory->get('http://foo.com/api'))->throwIf(false);
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
    }

    public async function testRequestExceptionIsThrownWhenUnlessConditionIsNotSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwUnless(false),
        ));
    }

    public async function testRequestExceptionIsNotThrownWhenUnlessConditionIsSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' =>
                Factory::response(dict['result' => dict['foo' => 'bar']], 400),
        ]);
        $response = (
            await $this->factory->get('http://foo.com/api')
        )->throwUnless(true);
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
    }

    public async function testRequestExceptionIsThrowIfConditionClosureIsSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        $hit = new \HH\Lib\Ref(false);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throwIf(
                    $response ==> $response->status() === 400,
                    ($response, $e) ==> {
                        self::assertSame(400, $response->status());
                        self::assertInstanceOf(RequestException::class, $e);
                        $hit->value = true;
                    },
                ),
        ));
        self::assertTrue($hit->value);
    }

    public async function testRequestExceptionIsNotThrownIfConditionClosureIsNotSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' =>
                Factory::response(dict['result' => dict['foo' => 'bar']], 400),
        ]);
        $hit = new \HH\Lib\Ref(false);
        $response = (await $this->factory->get('http://foo.com/api'))
            ->throwIf(
                $response ==> $response->status() !== 400,
                ($_, $_) ==> {
                    $hit->value = true;
                },
            );
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
        self::assertFalse($hit->value);
    }

    public async function testRequestExceptionIsThrownWhenUnlessConditionClosureIsNotSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throwUnless($response ==> $response->status() !== 400),
        ));
    }

    public async function testRequestExceptionIsNotThrownWhenUnlessConditionClosureIsSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' =>
                Factory::response(dict['result' => dict['foo' => 'bar']], 400),
        ]);
        $response = (await $this->factory->get('http://foo.com/api'))
            ->throwUnless($response ==> $response->status() === 400);
        self::assertSame('{"result":{"foo":"bar"}}', $response->body());
    }

    public async function testRequestExceptionIsThrownIfStatusCodeIsSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwIfStatus(400),
        ));
    }

    public async function testRequestExceptionIsThrownIfStatusCodeIsSatisfiedWithClosure(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throwIfStatus(($status, $_) ==> $status === 400),
        ));
    }

    public async function testRequestExceptionIsNotThrownIfStatusCodeIsNotSatisfied(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 400)]);
        self::assertFalse(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwIfStatus(500),
        ));
    }

    public async function testRequestExceptionIsThrownUnlessStatusCodeIsSatisfied(
    ): Awaitable<void> {
        $this->fakeStatusUrls();
        $is500 = ($status, $_) ==> $status === 500;
        foreach (
            dict['400' => true, '408' => true, '500' => false] as
                $code => $throws
        ) {
            self::assertSame($throws, await self::throwsRequestException(
                async () ==>
                    (await $this->factory->get('http://foo.com/api/'.$code))
                        ->throwUnlessStatus(500),
            ));
            self::assertSame($throws, await self::throwsRequestException(
                async () ==>
                    (await $this->factory->get('http://foo.com/api/'.$code))
                        ->throwUnlessStatus($is500),
            ));
        }
    }

    public async function testRequestExceptionIsThrownIfIsClientError(
    ): Awaitable<void> {
        $this->fakeStatusUrls();
        foreach (
            dict[
                '400' => true,
                '408' => true,
                '500' => false,
                '504' => false,
            ] as $code => $throws
        )
            self::assertSame($throws, await self::throwsRequestException(
                async () ==>
                    (await $this->factory->get('http://foo.com/api/'.$code))
                        ->throwIfClientError(),
            ));
    }

    public async function testRequestExceptionIsThrownIfIsServerError(
    ): Awaitable<void> {
        $this->fakeStatusUrls();
        foreach (
            dict[
                '400' => false,
                '408' => false,
                '500' => true,
                '504' => true,
            ] as $code => $throws
        )
            self::assertSame($throws, await self::throwsRequestException(
                async () ==>
                    (await $this->factory->get('http://foo.com/api/'.$code))
                        ->throwIfServerError(),
            ));
    }

    public async function testThrowIfStatusWorksWithNonErrorStatusCodes(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 201)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwIfStatus(201),
        ));
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throwIfStatus(($status, $_) ==> $status === 201),
        ));
    }

    public async function testThrowUnlessStatusWorksWithNonErrorStatusCodes(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::response('', 201)]);
        self::assertTrue(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwUnlessStatus(200),
        ));
        self::assertFalse(await self::throwsRequestException(
            async () ==> (
                await $this->factory->get('http://foo.com/api')
            )->throwUnlessStatus(201),
        ));
        self::assertTrue(await self::throwsRequestException(
            async () ==> (await $this->factory->get('http://foo.com/api'))
                ->throwUnlessStatus(($status, $_) ==> $status === 200),
        ));
    }
    private async function assertFakeConnectionFails(): Awaitable<void> {
        $exception = null;
        try {
            await $this->factory->post('https://example.com');
        } catch (ConnectionException $e) {
            $exception = $e;
        }
        self::assertSame('Fake', $exception?->getMessage());
        $this->factory->assertSentCount(1);
    }

    public async function testFakeConnectionException(): Awaitable<void> {
        $this->factory->fake(Factory::failedConnection('Fake'));
        await $this->assertFakeConnectionFails();
        $this->factory->assertSent(
            ($request, $response) ==>
                $request->url() === 'https://example.com' && $response is null,
        );
    }

    public async function testFakeConnectionExceptionWithinArray(
    ): Awaitable<void> {
        $this->factory->fake(dict['*' => Factory::failedConnection('Fake')]);
        await $this->assertFakeConnectionFails();
    }

    public async function testFakeConnectionExceptionWithinSequence(
    ): Awaitable<void> {
        $this->factory->fake(dict[
            '*' => $this->factory
                ->sequence()
                ->pushFailedConnection('Fake')
                ->push('Success'),
        ]);
        $seen = new \HH\Lib\Ref<?\Exception>(null);
        $response = await $this->factory
            ->retry(3, 0, ($e, $_, $_) ==> {
                $seen->value = $e;
                return true;
            })
            ->post('https://example.com');
        self::assertSame('Success', $response->body());
        self::assertInstanceOf(ConnectionException::class, $seen->value);
        self::assertSame('Fake', $seen->value?->getMessage());
        $this->factory->assertSentCount(2);
    }

    public function testPreventDuplicatedContentType(): void {
        $client = $this->factory->asJson();
        self::assertSame(
            'application/json',
            $client->getOptions()['headers']['content-type'] ?? null,
        );
        $client->asJson();
        $client->asJson();
        self::assertSame(
            'application/json',
            $client->getOptions()['headers']['content-type'] ?? null,
        );
        $client->contentType('foo');
        self::assertSame(
            'foo',
            $client->getOptions()['headers']['content-type'] ?? null,
        );
    }

    public async function testItCanAddGlobalRequestMiddleware(
    ): Awaitable<void> {
        $requests = new \HH\Lib\Ref<vec<Request>>(vec[]);
        $this->factory->fake(async ($r) ==> {
            $requests->value[] = $r;
            return Factory::response('expected content');
        });
        $this->factory->globalRequestMiddleware(
            $request ==>
                $request->withHeader('User-Agent', 'Laravel Framework/1.0'),
        );
        await $this->factory->post('http://forge.laravel.com');
        await $this->factory->post('http://laravel.com');
        self::assertSame(
            vec['Laravel Framework/1.0'],
            $requests->value[0]->header('User-Agent'),
        );
        self::assertSame(
            vec['Laravel Framework/1.0'],
            $requests->value[1]->header('User-Agent'),
        );
    }

    public async function testItCanAddGlobalResponseMiddleware(
    ): Awaitable<void> {
        $this->factory
            ->fake(async ($_) ==> Factory::response('expected content'));
        $this->factory->globalResponseMiddleware(
            $response ==> $response->withHeader('X-Foo', 'Bar'),
        );
        self::assertSame(
            'Bar',
            (await $this->factory->post('http://forge.laravel.com'))->header(
                'X-Foo',
            ),
        );
        self::assertSame(
            'Bar',
            (await $this->factory->post('http://laravel.com'))->header('X-Foo'),
        );
    }

    public function testItCanGetTheGlobalMiddleware(): void {
        $middleware = (
            Request $request,
            (function(Request): Awaitable<Response>) $next,
        ) ==> $next($request);
        $this->factory->globalMiddleware($middleware);
        self::assertSame(
            vec[$middleware],
            $this->factory->getGlobalMiddleware(),
        );
    }

    public async function testItCanAddRequestMiddleware(): Awaitable<void> {
        $requests = new \HH\Lib\Ref<vec<Request>>(vec[]);
        $this->factory->fake(async ($r) ==> {
            $requests->value[] = $r;
            return Factory::response('expected content');
        });
        await $this->factory
            ->withRequestMiddleware(
                $request ==>
                    $request->withHeader('User-Agent', 'Laravel Framework/1.0'),
            )
            ->post('http://forge.laravel.com');
        await $this->factory->post('http://laravel.com');
        self::assertSame(
            vec['Laravel Framework/1.0'],
            $requests->value[0]->header('User-Agent'),
        );
        self::assertNotSame(
            vec['Laravel Framework/1.0'],
            $requests->value[1]->header('User-Agent'),
        );
    }

    public async function testItCanAddResponseMiddleware(): Awaitable<void> {
        $this->factory
            ->fake(async ($_) ==> Factory::response('expected content'));
        $first = await $this->factory
            ->withResponseMiddleware(
                $response ==> $response->withHeader('X-Foo', 'Bar'),
            )
            ->post('http://forge.laravel.com');
        $second = await $this->factory->post('http://laravel.com');
        self::assertSame('Bar', $first->header('X-Foo'));
        self::assertSame('', $second->header('X-Foo'));
    }

    public async function testAfterResponse(): Awaitable<void> {
        $this->factory
            ->fake(dict['http://200.com*' => Factory::response('OK')]);
        $response = await $this->factory
            ->createPendingRequest()
            ->afterResponse($_ ==> null)
            ->afterResponse(
                $r ==> Factory::response(\HH\Lib\Str\lowercase($r->body())),
            )
            ->get('http://200.com');
        self::assertSame('ok', $response->body());
    }

    public function testJsonDecodingWithEmptyArrayRespectsKeyAccess(): void {
        $response = Factory::response('[]');
        self::assertNull($response->json('missing'));
        self::assertSame('fallback', $response->json('missing', 'fallback'));
    }

    public async function testUrlsWithoutTemplateExpressionsAreNotExpanded(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withUrlParameters(dict['page' => 'docs'])
            ->get('https://laravel.com/docs');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'https://laravel.com/docs',
        );
    }

    public async function testUrlsWithTemplateExpressionsAreStillExpanded(
    ): Awaitable<void> {
        $this->factory->fake();
        await $this->factory
            ->withUrlParameters(dict[
                'endpoint' => 'https://laravel.com',
                'page' => 'docs',
            ])
            ->get('{+endpoint}/{page}');
        $this->factory->assertSent(
            ($request, $_) ==> $request->url() === 'https://laravel.com/docs',
        );
    }
}

<<__EntryPoint>>
async function laravel_http_client_test(): Awaitable<void> {
    await (new HttpClientTest())->run();
}
