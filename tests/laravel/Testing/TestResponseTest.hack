namespace Hacklar\Test\Laravel\Testing;

use namespace HH\Lib\{C, Str};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Http\Cookie;
use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Encryption\Encrypter as EncrypterContract;
use type Illuminate\Contracts\View\{View, ViewWith};
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Http\{JsonResponse, RedirectResponse, Request, Response};
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Session\{ArraySessionHandler, NullSessionHandler, Store};
use type Illuminate\Support\{Collection, MessageBag, ViewErrorBag};
use type Illuminate\Testing\{LoggedExceptionCollection, TestResponse};
use type Illuminate\Testing\Fluent\AssertableJson;

/**
 * Port of laravel/framework tests/Testing/TestResponseTest.php.
 *
 * Hack differences:
 * - PHPUnit's AssertionFailedError and ExpectationFailedException are
 *   HackCompat\Testing\AssertionFailedError; expectException() and
 *   expectExceptionObject() (which checks the message contains the given
 *   text) become fails() and failsWith() around the call.
 * - The JMac view double is MockView, a stub of the view contract; its
 *   rendered text is the response content and the view is the original.
 * - Laravel reads the session from the container's 'session.store'; here
 *   the response's request carries the session, so the session tests
 *   build a Request with the store as its session.
 * - The global container is reset for each test, as upstream does; the
 *   cookie tests bind the Encrypter contract and the location tests the
 *   UrlGenerator in it.
 * - Streamed responses are Response::stream() and Response::file().
 * - PHP arrays with implicit keys are dicts with the integer keys PHP
 *   would assign; expected messages that quote PHP's var_export of
 *   strings are unchanged.
 * - Response status constants are written as numbers.
 * - HackCompat's Assert words comparison failures as "... is identical
 *   to ..." and "... matches expected ...", so the cases that check
 *   PHPUnit's "two strings are identical" / "two arrays are equal" look
 *   for those phrases instead.
 *
 * Left out:
 * - testAssertViewHasModel and the four testAssertViewHasEloquentCollection
 *   cases: view values are compared with assertEquals or a callback;
 *   models and Eloquent collections are typed records with no
 *   model-specific comparison in assertViewHas.
 * - testAssertStreamedJsonContent, testJsonAssertionsOnStreamedJsonContent:
 *   there is no StreamedJsonResponse with generator data.
 * - testAssertStreamedJsonFile: TestResponse decodes JSON from the content,
 *   not from a streamed file (testAssertStreamedBinaryFile is ported).
 * - testAssertJsonPathWithEnum, testAssertJsonPathWithEnumCanFail: the
 *   JSON path expectation case type has no enum member.
 * - testAssertDownloadOfferedWorksWithBinaryFileResponse,
 *   testAssertDownloadOfferedFailsWithInlineContentDisposition,
 *   testCanBeCreatedFromBinaryFileResponses: there is no
 *   BinaryFileResponse with a content disposition or getFile().
 * - testMacroable: TestResponse is not macroable (no __call).
 * - testAssertSessionHasAllShowsAllMismatches: AssertionFailedError has no
 *   comparison failure diff.
 * - testAssertJsonSerializedSessionHasErrors,
 *   testValidationErrorsAreIncludedInAssertionFailureWhenSessionIsJsonSerialized,
 *   testValidationErrorsAreIncludedInAssertionFailureWhenJsonSerializedSessionIsNotSaved:
 *   the error bag stays an object in the store; JSON serialization only
 *   happens in the handler, which the response does not read back.
 * - testItHandlesEncodedJson: the gzip-looking literal is PHP binary
 *   string syntax with no Hack equivalent.
 *
 * Left out by name:
 * - Eloquent collection comparison in assertViewHas (view values are
 *   compared with assertEquals or a callback):
 *   testAssertViewHasEloquentCollectionRespectsOrder,
 *   testAssertViewHasEloquentCollectionRespectsType,
 *   testAssertViewHasEloquentCollectionRespectsSize.
 */
final class TestResponseTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Container::setInstance(new Container());
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    // PHPUnit's expectException(AssertionFailedError::class), optionally
    // with expectExceptionMessage (a substring).
    private static function fails(
        (function(): mixed) $callback,
        ?string $contains = null,
    ): void {
        try {
            $callback();
        } catch (AssertionFailedError $e) {
            if ($contains is nonnull)
                self::assertStringContainsString($contains, $e->getMessage());
            return;
        }
        self::fail('Failed asserting that an AssertionFailedError was thrown.');
    }

    // The failure message, which must be thrown.
    private static function failure((function(): mixed) $callback): string {
        try {
            $callback();
        } catch (AssertionFailedError $e) {
            return $e->getMessage();
        }
        self::fail('Failed asserting that an AssertionFailedError was thrown.');
    }

    private static function makeMockResponse(
        string $render,
        dict<string, mixed> $data = dict[],
        string $name = 'view',
    ): TestResponse {
        $view = new MockView($name, $data, $render);
        $response = new Response($render);
        $response->original = $view;
        return TestResponse::fromBaseResponse($response);
    }

    private static function status(int $code): TestResponse {
        return TestResponse::fromBaseResponse(
            (new Response())->setStatusCode($code),
        );
    }

    // The upstream pattern: passes with $code, fails on 200 with the
    // standard message.
    private static function checkStatus(
        int $code,
        (function(TestResponse): mixed) $assert,
    ): void {
        $assert(self::status($code));
        self::fails(
            () ==> $assert(self::status(200)),
            'Expected response status code ['.
            (string)$code.
            "] but received 200.\nFailed asserting that 200 is identical to ".
            (string)$code.
            '.',
        );
    }

    private static function sessionResponse(
        Store $store,
        ?Response $response = null,
    ): TestResponse {
        $request = Request::create('/');
        $request->session = $store;
        return new TestResponse($response ?? new Response(), $request);
    }

    private static function arrayStore(): Store {
        return new Store('test-session', new ArraySessionHandler(1));
    }

    private static function storeWithErrors(
        dict<arraykey, mixed> $messages,
    ): Store {
        $store = self::arrayStore();
        $errorBag = new ViewErrorBag();
        $store->put('errors', $errorBag);
        $errorBag->put('default', new MessageBag($messages));
        return $store;
    }

    private static function json(mixed $data): TestResponse {
        return TestResponse::fromBaseResponse(
            (new Response())->setContent(\json_encode($data)),
        );
    }

    public function testAssertViewIs(): void {
        $response = self::makeMockResponse(
            'hello world',
            dict['foo' => 'bar'],
            'dir.my-view',
        );
        $response->assertViewIs('dir.my-view');
    }

    public function testAssertViewHas(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewHas('foo');
    }

    public function testAssertViewHasWithClosure(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewHas('foo', $value ==> $value === 'bar');
    }

    public function testAssertViewHasWithValue(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewHas('foo', 'bar');
    }

    public function testAssertViewHasNested(): void {
        $response = self::makeMockResponse(
            'hello world',
            dict['foo' => dict['nested' => 'bar']],
        );
        $response->assertViewHas('foo.nested');
    }

    public function testAssertViewHasWithNestedValue(): void {
        $response = self::makeMockResponse(
            'hello world',
            dict['foo' => dict['nested' => 'bar']],
        );
        $response->assertViewHas('foo.nested', 'bar');
    }

    public function testAssertViewHasWithArray(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewHas(dict['foo' => 'bar']);
    }

    public function testAssertViewHasAll(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewHasAll(dict['foo' => 'bar']);
    }

    public function testAssertViewMissing(): void {
        $response = self::makeMockResponse('hello world', dict['foo' => 'bar']);
        $response->assertViewMissing('baz');
    }

    public function testAssertViewMissingNested(): void {
        $response = self::makeMockResponse(
            'hello world',
            dict['foo' => dict['nested' => 'bar']],
        );
        $response->assertViewMissing('foo.baz');
    }

    public function testViewData(): void {
        $response = self::makeMockResponse(
            'hello world',
            dict['foo' => 'bar', 'baz' => 'qux'],
        );
        self::assertSame('bar', $response->viewData('foo'));
        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'qux'],
            $response->viewData(),
        );
    }

    public function testAssertContent(): void {
        $response = self::makeMockResponse('expected response data');
        $response->assertContent('expected response data');
        self::assertStringContainsString(
            ' is identical to ',
            self::failure(() ==> $response->assertContent('expected')),
        );
        self::assertStringContainsString(
            ' is identical to ',
            self::failure(
                () ==> $response->assertContent(
                    'expected response data with extra',
                ),
            ),
        );
    }

    private static function streamed(string $content): TestResponse {
        return TestResponse::fromBaseResponse(
            Response::stream('text/plain', () ==> vec[$content]),
        );
    }

    public function testAssertStreamedAndAssertNotStreamed(): void {
        $notStreamedResponse = self::makeMockResponse('expected response data');
        $streamedResponse = self::streamed('expected response data');
        $notStreamedResponse->assertNotStreamed();
        $streamedResponse->assertStreamed();
        self::assertSame(
            "Expected the response to be streamed, but it wasn't.\nFailed asserting that false is true.",
            self::failure(() ==> $notStreamedResponse->assertStreamed()),
        );
        self::assertSame(
            "Response was unexpectedly streamed.\nFailed asserting that false is true.",
            self::failure(() ==> $streamedResponse->assertNotStreamed()),
        );
    }

    public function testAssertStreamedContent(): void {
        $response = self::streamed('expected response data');
        $response->assertStreamedContent('expected response data');
        self::assertStringContainsString(
            ' is identical to ',
            self::failure(() ==> $response->assertStreamedContent('expected')),
        );
        self::assertStringContainsString(
            ' is identical to ',
            self::failure(
                () ==> $response->assertStreamedContent(
                    'expected response data with extra',
                ),
            ),
        );
    }

    public function testAssertStreamedBinaryFile(): void {
        $path = (string)\sys_get_temp_dir().'/test-response-file.json';
        \file_put_contents($path, '{"foo":"bar"}');
        try {
            $response = TestResponse::fromBaseResponse(
                Response::file($path, 'application/json'),
            );
            $response->assertStreamedContent('{"foo":"bar"}');
            self::assertStringContainsString(
                ' is identical to ',
                self::failure(
                    () ==> $response->assertStreamedContent(
                        'not expected response string',
                    ),
                ),
            );
        } finally {
            \unlink($path);
        }
    }

    const string LIST_HTML =
        '<ul><li>foo</li><li>bar</li><li>baz</li><li>foo</li></ul>';

    public function testAssertSee(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertSee('foo');
        $response->assertSee(vec['baz', 'bar']);
    }

    public function testAssertSeeCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(() ==> $response->assertSee('item'));
        self::fails(() ==> $response->assertSee(vec['not', 'found']));
    }

    public function testAssertSeeEscaped(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        $response->assertSee('laravel & php');
        $response->assertSee(vec['php & friends', 'laravel & php']);
    }

    public function testAssertSeeEscapedCanFail(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        self::fails(() ==> $response->assertSee('foo & bar'));
        self::fails(() ==> $response->assertSee(vec['bar & baz', 'baz & qux']));
    }

    public function testAssertSeeHtml(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertSeeHtml('<li>foo</li>');
        $response->assertSeeHtml(vec['<li>baz</li>', '<li>bar</li>']);
    }

    public function testAssertSeeHtmlCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(() ==> $response->assertSeeHtml('<li>item</li>'));
        self::fails(
            () ==>
                $response->assertSeeHtml(vec['<li>not</li>', '<li>found</li>']),
        );
    }

    public function testAssertSeeInOrder(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertSeeInOrder(vec['foo', 'bar', 'baz']);
        $response->assertSeeInOrder(vec['foo', 'bar', 'baz', 'foo']);
    }

    public function testAssertSeeInOrderCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(
            () ==> $response->assertSeeInOrder(vec['baz', 'bar', 'foo']),
        );
    }

    public function testAssertSeeInOrderCanFail2(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(
            () ==> $response->assertSeeInOrder(vec['foo', 'qux', 'bar', 'baz']),
        );
    }

    public function testAssertSeeHtmlInOrder(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertSeeHtmlInOrder(
            vec['<li>foo</li>', '<li>bar</li>', '<li>baz</li>'],
        );
        $response->assertSeeHtmlInOrder(
            vec['<li>foo</li>', '<li>bar</li>', '<li>baz</li>', '<li>foo</li>'],
        );
    }

    public function testAssertSeeHtmlInOrderCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(
            () ==> $response->assertSeeHtmlInOrder(
                vec['<li>baz</li>', '<li>bar</li>', '<li>foo</li>'],
            ),
        );
    }

    public function testAssertSeeHtmlInOrderCanFail2(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(
            () ==> $response->assertSeeHtmlInOrder(
                vec[
                    '<li>foo</li>',
                    '<li>qux</li>',
                    '<li>bar</li>',
                    '<li>baz</li>',
                ],
            ),
        );
    }

    public function testAssertSeeText(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong>baz<strong>qux</strong>',
        );
        $response->assertSeeText('foobar');
        $response->assertSeeText(vec['bazqux', 'foobar']);
    }

    public function testAssertSeeTextCanFail(): void {
        $response = self::makeMockResponse('foo<strong>bar</strong>');
        self::fails(
            () ==> $response->assertSeeText('bazfoo'),
            'Failed asserting that \'foo<strong>bar</strong>\' contains "bazfoo".',
        );
        self::fails(() ==> $response->assertSeeText(vec['bazfoo', 'barqux']));
    }

    public function testAssertSeeTextEscaped(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        $response->assertSeeText('laravel & php');
        $response->assertSeeText(vec['php & friends', 'laravel & php']);
    }

    const string WHITESPACE_HTML =
        "<p>\n    Hello,\n    laravel &amp; php &amp; friends\n</p>,";

    public function testAssertSeeTextWhitespace(): void {
        $response = self::makeMockResponse(self::WHITESPACE_HTML);
        $response->assertSeeText('Hello, laravel & php & friends');
    }

    public function testAssertSeeTextEscapedCanFail(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        self::fails(() ==> $response->assertSeeText('foo & bar'));
        self::fails(
            () ==> $response->assertSeeText(vec['foo & bar', 'bar & baz']),
        );
    }

    public function testAssertSeeTextInOrder(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong> baz <strong>foo</strong>',
        );
        $response->assertSeeTextInOrder(vec['foobar', 'baz']);
        $response->assertSeeTextInOrder(vec['foobar', 'baz', 'foo']);
    }

    public function testAssertSeeTextInOrderEscaped(): void {
        $response = self::makeMockResponse(
            '<strong>laravel &amp; php</strong> <i>phpstorm &gt; sublime</i>',
        );
        $response->assertSeeTextInOrder(
            vec['laravel & php', 'phpstorm > sublime'],
        );
    }

    public function testAssertSeeTextInOrderWhitespace(): void {
        $response = self::makeMockResponse(self::WHITESPACE_HTML);
        $response->assertSeeTextInOrder(
            vec['Hello', 'laravel & php', 'friends'],
        );
    }

    public function testAssertSeeTextInOrderCanFail(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong> baz <strong>foo</strong>',
        );
        self::fails(
            () ==> $response->assertSeeTextInOrder(vec['baz', 'foobar']),
            'Failed asserting that \'foo<strong>bar</strong> baz <strong>foo</strong>\' contains "foobar" in specified order.',
        );
    }

    public function testAssertSeeTextInOrderCanFail2(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong> baz <strong>foo</strong>',
        );
        self::fails(
            () ==> $response->assertSeeTextInOrder(vec['foobar', 'qux', 'baz']),
        );
    }

    public function testAssertDontSee(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertDontSee('laravel');
        $response->assertDontSee(vec['php', 'friends']);
    }

    public function testAssertDontSeeCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(() ==> $response->assertDontSee('foo'));
        self::fails(() ==> $response->assertDontSee(vec['baz', 'bar']));
    }

    public function testAssertDontSeeEscaped(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        $response->assertDontSee('foo & bar');
        $response->assertDontSee(vec['bar & baz', 'foo & bar']);
    }

    public function testAssertDontSeeEscapedCanFail(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        self::fails(() ==> $response->assertDontSee('laravel & php'));
        self::fails(
            () ==>
                $response->assertDontSee(vec['php & friends', 'laravel & php']),
        );
    }

    public function testAssertDontSeeHtml(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        $response->assertDontSeeHtml('<li>laravel</li>');
        $response->assertDontSeeHtml(vec['<li>php</li>', '<li>friends</li>']);
    }

    public function testAssertDontSeeHtmlCanFail(): void {
        $response = self::makeMockResponse(self::LIST_HTML);
        self::fails(() ==> $response->assertDontSeeHtml('<li>foo</li>'));
        self::fails(
            () ==> $response->assertDontSeeHtml(
                vec['<li>baz</li>', '<li>bar</li>'],
            ),
        );
    }

    public function testAssertDontSeeText(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong>baz<strong>qux</strong>',
        );
        $response->assertDontSeeText('laravelphp');
        $response->assertDontSeeText(vec['phpfriends', 'laravelphp']);
    }

    public function testAssertDontSeeTextCanFail(): void {
        $response = self::makeMockResponse(
            'foo<strong>bar</strong>baz<strong>qux</strong>',
        );
        self::fails(
            () ==> $response->assertDontSeeText('foobar'),
            'Failed asserting that \'foo<strong>bar</strong>baz<strong>qux</strong>\' does not contain "foobar".',
        );
        self::fails(
            () ==> $response->assertDontSeeText(vec['bazqux', 'foobar']),
        );
    }

    public function testAssertDontSeeTextEscaped(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        $response->assertDontSeeText('foo & bar');
        $response->assertDontSeeText(vec['bar & baz', 'foo & bar']);
    }

    public function testAssertDontSeeTextEscapedCanFail(): void {
        $response = self::makeMockResponse('laravel &amp; php &amp; friends');
        self::fails(() ==> $response->assertDontSeeText('laravel & php'));
        self::fails(
            () ==> $response->assertDontSeeText(
                vec['php & friends', 'laravel & php'],
            ),
        );
    }

    // testAssertOk and its siblings: a 500 response fails the assertion.
    private static function failsOn500(
        (function(TestResponse): mixed) $assert,
    ): void {
        self::fails(
            () ==> $assert(self::status(500)),
            'Expected response status code',
        );
    }

    public function testAssertOk(): void {
        self::failsOn500($r ==> $r->assertOk());
    }

    public function testAssertCreated(): void {
        self::failsOn500($r ==> $r->assertCreated());
    }

    public function testAssertNotFound(): void {
        self::failsOn500($r ==> $r->assertNotFound());
    }

    public function testAssertForbidden(): void {
        self::failsOn500($r ==> $r->assertForbidden());
    }

    public function testAssertUnauthorized(): void {
        self::failsOn500($r ==> $r->assertUnauthorized());
    }

    public function testAssertUnprocessable(): void {
        self::failsOn500($r ==> $r->assertUnprocessable());
    }

    public function testAssertNoContentAsserts204StatusCodeByDefault(): void {
        self::failsOn500($r ==> $r->assertNoContent());
    }

    public function testAssertMethodNotAllowed(): void {
        self::checkStatus(405, $r ==> $r->assertMethodNotAllowed());
    }

    public function testAssertNotAcceptable(): void {
        self::checkStatus(406, $r ==> $r->assertNotAcceptable());
    }

    public function testAssertBadRequest(): void {
        self::checkStatus(400, $r ==> $r->assertBadRequest());
    }

    public function testAssertRequestTimeout(): void {
        self::checkStatus(408, $r ==> $r->assertRequestTimeout());
    }

    public function testAssertPaymentRequired(): void {
        self::checkStatus(402, $r ==> $r->assertPaymentRequired());
    }

    public function testAssertMovedPermanently(): void {
        self::checkStatus(301, $r ==> $r->assertMovedPermanently());
    }

    public function testAssertFound(): void {
        self::checkStatus(302, $r ==> $r->assertFound());
    }

    public function testAssertNotModified(): void {
        self::checkStatus(304, $r ==> $r->assertNotModified());
    }

    public function testAssertTemporaryRedirect(): void {
        self::checkStatus(307, $r ==> $r->assertTemporaryRedirect());
    }

    public function testAssertPermanentRedirect(): void {
        self::checkStatus(308, $r ==> $r->assertPermanentRedirect());
    }

    public function testAssertConflict(): void {
        self::checkStatus(409, $r ==> $r->assertConflict());
    }

    public function testAssertGone(): void {
        self::checkStatus(410, $r ==> $r->assertGone());
    }

    public function testAssertTooManyRequests(): void {
        self::checkStatus(429, $r ==> $r->assertTooManyRequests());
    }

    public function testAssertAccepted(): void {
        self::checkStatus(202, $r ==> $r->assertAccepted());
    }

    public function testAssertFailedDependency(): void {
        self::checkStatus(424, $r ==> $r->assertFailedDependency());
    }

    public function testAssertInternalServerError(): void {
        self::checkStatus(500, $r ==> $r->assertInternalServerError());
    }

    public function testAssertServiceUnavailable(): void {
        self::checkStatus(503, $r ==> $r->assertServiceUnavailable());
    }

    public function testAssertClientError(): void {
        self::status(400)->assertClientError();
    }

    public function testAssertServerError(): void {
        self::status(500)->assertServerError();
    }

    public function testAssertNoContentAssertsExpectedStatusCode(): void {
        self::failsOn500($r ==> $r->assertNoContent(418));
    }

    public function testAssertNoContentAssertsEmptyContent(): void {
        $base = (new Response())->setStatusCode(204);
        $base->setContent('non-empty-response-content');
        self::fails(
            () ==> TestResponse::fromBaseResponse($base)->assertNoContent(),
            'Response content is not empty',
        );
    }

    public function testAssertStatus(): void {
        self::failsOn500($r ==> $r->assertStatus(401));
    }

    public function testAssertHeader(): void {
        $base = (new Response())->header('Location', '/foo');
        self::fails(
            () ==> TestResponse::fromBaseResponse($base)
                ->assertHeader('Location', '/bar'),
        );
    }

    public function testAssertHeaderMissing(): void {
        $base = (new Response())->header('Location', '/foo');
        self::fails(
            () ==> TestResponse::fromBaseResponse($base)
                ->assertHeaderMissing('Location'),
            'Unexpected header [Location] is present on response.',
        );
    }

    public function testAssertPrecognitionSuccessfulWithMissingHeader(): void {
        $response = TestResponse::fromBaseResponse(new Response('', 204));
        self::fails(
            () ==> $response->assertSuccessfulPrecognition(),
            'Header [Precognition-Success] not present on response.',
        );
    }

    public function testAssertPrecognitionSuccessfulWithIncorrectValue(): void {
        $base = (new Response('', 204))->header('Precognition-Success', '');
        self::fails(
            () ==> TestResponse::fromBaseResponse($base)
                ->assertSuccessfulPrecognition(),
            'The Precognition-Success header was found, but the value is not `true`.',
        );
    }

    private static function single(): TestResponse {
        return TestResponse::fromBaseResponse(
            new Response(new JsonSerializableSingleResourceStub()),
        );
    }

    private static function mixed(): TestResponse {
        return TestResponse::fromBaseResponse(
            new Response(new JsonSerializableMixedResourcesStub()),
        );
    }

    private static function integers(): TestResponse {
        return TestResponse::fromBaseResponse(
            new Response(new JsonSerializableSingleResourceWithIntegersStub()),
        );
    }

    public function testAssertJsonWithArray(): void {
        $resource = new JsonSerializableSingleResourceStub();
        self::single()->assertJson($resource->jsonSerialize());
    }

    public function testAssertJsonWithNull(): void {
        $response = TestResponse::fromBaseResponse(new Response(null));
        $resource = new JsonSerializableSingleResourceStub();
        self::fails(
            () ==> $response->assertJson($resource->jsonSerialize()),
            'Invalid JSON was returned from the route.',
        );
    }

    public function testAssertJsonWithFluent(): void {
        self::single()->assertJson((AssertableJson $json) ==> {
            $json->where('0.foo', 'foo 0');
            $json->where('0.meta', vec[]);
        });
    }

    public function testAssertJsonWithFluentFailsWhenNotInteractingWithAllProps(
    ): void {
        self::fails(
            () ==> self::mixed()->assertJson((AssertableJson $json) ==> {
                $json->where('foo', 'bar');
            }),
            'Unexpected properties were found on the root level.',
        );
    }

    public function testAssertJsonWithFluentSkipsInteractionWhenTopLevelKeysNonAssociative(
    ): void {
        $response = TestResponse::fromBaseResponse(
            new Response(vec[dict['foo' => 'bar'], dict['foo' => 'baz']]),
        );
        $response->assertJson((AssertableJson $_json) ==> {});
    }

    public function testAssertJsonWithFluentHasAnyThrows(): void {
        $response = TestResponse::fromBaseResponse(new Response(vec[]));
        self::fails(
            () ==> $response->assertJson((AssertableJson $json) ==> {
                $json->hasAny('data', 'errors', 'meta');
            }),
            'None of properties [data, errors, meta] exist.',
        );
    }

    public function testAssertJsonWithFluentHasAnyPasses(): void {
        $response =
            TestResponse::fromBaseResponse(new Response(dict['data' => vec[]]));
        $response->assertJson((AssertableJson $json) ==> {
            $json->hasAny('data', 'errors', 'meta');
        });
    }

    public function testAssertSimilarJsonWithMixed(): void {
        $response = self::mixed();
        $expected = (new JsonSerializableMixedResourcesStub())->jsonSerialize();
        $response->assertSimilarJson($expected);
        $bars = ($expected['bars'] ?? null) as vec<_>;
        $bars[0] = dict['bar' => 'foo 2', 'foo' => 'bar 2'];
        $bars[2] = dict['bar' => 'foo 0', 'foo' => 'bar 0'];
        $expected['bars'] = $bars;
        $response->assertSimilarJson($expected);
    }

    public function testAssertExactJsonWithMixedWhenDataIsExactlySame(): void {
        $expected = (new JsonSerializableMixedResourcesStub())->jsonSerialize();
        self::mixed()->assertExactJson($expected);
    }

    public function testAssertExactJsonWithMixedWhenDataIsSimilar(): void {
        $expected = (new JsonSerializableMixedResourcesStub())->jsonSerialize();
        $bars = ($expected['bars'] ?? null) as vec<_>;
        $bars[0] = dict['bar' => 'foo 2', 'foo' => 'bar 2'];
        $bars[2] = dict['bar' => 'foo 0', 'foo' => 'bar 0'];
        $expected['bars'] = $bars;
        self::fails(
            () ==> self::mixed()->assertExactJson($expected),
            ' matches expected ',
        );
    }

    public function testAssertJsonPath(): void {
        $response = self::single();
        $response->assertJsonPath('0.foo', 'foo 0');
        $response->assertJsonPath('0.foo', 'foo 0');
        $response->assertJsonPath('0.bar', 'bar 0');
        $response->assertJsonPath('0.foobar', 'foobar 0');

        $response = self::mixed();
        $response->assertJsonPath('foo', 'bar');
        $response->assertJsonPath('foobar.foobar_foo', 'foo');
        $response->assertJsonPath('foobar.foobar_bar', 'bar');
        $response->assertJsonPath('foobar.foobar_foo', 'foo')
            ->assertJsonPath('foobar.foobar_bar', 'bar');
        $response->assertJsonPath('bars', vec[
            dict['bar' => 'foo 0', 'foo' => 'bar 0'],
            dict['bar' => 'foo 1', 'foo' => 'bar 1'],
            dict['bar' => 'foo 2', 'foo' => 'bar 2'],
        ]);
        $response->assertJsonPath(
            'bars.0',
            dict['bar' => 'foo 0', 'foo' => 'bar 0'],
        );

        $response = self::integers();
        $response->assertJsonPath('0.id', 10);
        $response->assertJsonPath('1.id', 20);
        $response->assertJsonPath('2.id', 30);
    }

    public function testAssertJsonPathCanFail(): void {
        self::fails(
            () ==> self::integers()->assertJsonPath('0.id', '10'),
            'Failed asserting that 10 is identical to \'10\'.',
        );
    }

    public function testAssertJsonPathWithClosure(): void {
        $response = TestResponse::fromBaseResponse(
            new Response(dict['data' => dict['foo' => 'bar']]),
        );
        $response->assertJsonPath('data.foo', $value ==> $value === 'bar');
    }

    public function testAssertJsonPathWithClosureCanFail(): void {
        $response = TestResponse::fromBaseResponse(
            new Response(dict['data' => dict['foo' => 'bar']]),
        );
        self::fails(
            () ==> $response->assertJsonPath(
                'data.foo',
                $value ==> $value === null,
            ),
            'Failed asserting that false is true.',
        );
    }

    public function testAssertJsonPathCanonicalizing(): void {
        $response = self::single();
        $response->assertJsonPathCanonicalizing(
            '*.foo',
            vec['foo 0', 'foo 1', 'foo 2', 'foo 3'],
        );
        $response->assertJsonPathCanonicalizing(
            '*.foo',
            vec['foo 1', 'foo 0', 'foo 3', 'foo 2'],
        );
        $response = self::integers();
        $response->assertJsonPathCanonicalizing('*.id', vec[10, 20, 30]);
        $response->assertJsonPathCanonicalizing('*.id', vec[30, 10, 20]);
    }

    public function testAssertJsonPathCanonicalizingCanFail(): void {
        self::fails(
            () ==> self::single()->assertJsonPathCanonicalizing(
                '*.foo',
                vec['foo 0', 'foo 2', 'foo 3'],
            ),
            ' matches expected ',
        );
    }

    public function testAssertJsonPathsCanonicalizing(): void {
        $response = TestResponse::fromBaseResponse(new Response(dict[
            'data' => vec[
                dict['id' => 10, 'name' => 'Taylor'],
                dict['id' => 20, 'name' => 'Mohamed'],
                dict['id' => 30, 'name' => 'Nuno'],
            ],
        ]));
        $response->assertJsonPathsCanonicalizing(dict[
            'data.*.id' => vec[30, 10, 20],
            'data.*.name' => vec['Nuno', 'Taylor', 'Mohamed'],
        ]);
    }

    public function testAssertJsonPathsCanonicalizingCanFail(): void {
        self::fails(
            () ==> self::single()->assertJsonPathsCanonicalizing(dict[
                '*.foo' => vec['foo 0', 'foo 2', 'foo 3'],
            ]),
            ' matches expected ',
        );
    }

    public function testAssertJsonPaths(): void {
        $response = TestResponse::fromBaseResponse(new Response(dict[
            'data' => dict['id' => 1, 'name' => 'Taylor'],
            'meta' => dict['count' => 3],
        ]));
        $response->assertJsonPaths(dict[
            'data.id' => 1,
            'data.name' => $value ==> $value === 'Taylor',
            'meta.count' => 3,
        ]);
    }

    public function testAssertJsonPathsCanFail(): void {
        self::fails(
            () ==> self::integers()->assertJsonPaths(dict[
                '0.id' => 11,
                '1.id' => 20,
            ]),
            'Failed asserting that 10 is identical to 11.',
        );
    }

    public function testAssertJsonFragment(): void {
        $response = self::single();
        $response->assertJsonFragment(dict['foo' => 'foo 0']);
        $response->assertJsonFragment(
            dict['foo' => 'foo 0', 'bar' => 'bar 0', 'foobar' => 'foobar 0'],
        );

        $response = self::mixed();
        $response->assertJsonFragment(dict['foo' => 'bar']);
        $response->assertJsonFragment(dict['foobar_foo' => 'foo']);
        $response->assertJsonFragment(
            dict[
                'foobar' => dict['foobar_foo' => 'foo', 'foobar_bar' => 'bar'],
            ],
        );
        $response->assertJsonFragment(dict[
            'foo' => 'bar 0',
            'bar' => dict['foo' => 'bar 0', 'bar' => 'foo 0'],
        ]);

        self::integers()->assertJsonFragment(dict['id' => 10]);
    }

    public function testAssertJsonFragments(): void {
        $response = self::single();
        $response->assertJsonFragments(vec[dict['foo' => 'foo 0']]);
        $response->assertJsonFragments(
            vec[dict['foo' => 'foo 0'], dict['foo' => 'foo 1']],
        );
    }

    public function testAssertJsonFragmentCanFail(): void {
        self::fails(
            () ==> self::integers()->assertJsonFragment(dict['id' => 1]),
        );
    }

    public function testAssertJsonFragmentUnicodeCanFail(): void {
        $response = TestResponse::fromBaseResponse(
            new Response(new JsonSerializableSingleResourceWithUnicodeStub()),
        );
        $message = self::failure(
            () ==> $response->assertJsonFragment(dict['id' => 1]),
        );
        self::assertMatchesRegularExpression(
            '/Привет|Мир/u',
            $message,
        );
    }

    public function testAssertJsonStructure(): void {
        $response = self::mixed();
        // Without structure
        $response->assertJsonStructure();
        // At root
        $response->assertJsonStructure(vec['foo']);
        // Nested
        $response->assertJsonStructure(
            dict['foobar' => vec['foobar_foo', 'foobar_bar']],
        );
        // Wildcard (repeating structure)
        $response->assertJsonStructure(
            dict['bars' => dict['*' => vec['bar', 'foo']]],
        );
        // Wildcard (numeric keys)
        $response->assertJsonStructure(
            dict['numeric_keys' => dict['*' => vec['bar', 'foo']]],
        );
        // Nested after wildcard
        $response->assertJsonStructure(dict[
            'baz' => dict['*' => dict[0 => 'foo', 'bar' => vec['foo', 'bar']]],
        ]);
        // Wildcard (repeating structure) at root
        self::single()->assertJsonStructure(
            dict['*' => vec['foo', 'bar', 'foobar']],
        );
    }

    public function testAssertExactJsonStructure(): void {
        $response = self::mixed();
        // Without structure
        $response->assertExactJsonStructure();
        // At root
        self::fails(() ==> $response->assertExactJsonStructure(vec['foo']));
        $response->assertExactJsonStructure(
            vec['foo', 'foobar', 0, 'bars', 'baz', 'barfoo', 'numeric_keys'],
        );
        // Nested
        self::fails(
            () ==> $response->assertExactJsonStructure(dict[
                'foobar' => vec['foobar_foo'],
                0 => 'foo',
                1 => 0,
                2 => 'bars',
                3 => 'baz',
                4 => 'barfoo',
                5 => 'numeric_keys',
            ]),
        );
        $response->assertExactJsonStructure(dict[
            'foobar' => vec['foobar_foo', 'foobar_bar'],
            0 => 'foo',
            1 => 0,
            2 => 'bars',
            3 => 'baz',
            4 => 'barfoo',
            5 => 'numeric_keys',
        ]);
        // Wildcard (repeating structure)
        self::fails(
            () ==> $response->assertExactJsonStructure(dict[
                'bars' => dict['*' => vec['bar']],
                0 => 'foo',
                1 => 'foobar',
                2 => 0,
                3 => 'baz',
                4 => 'barfoo',
                5 => 'numeric_keys',
            ]),
        );
        $response->assertExactJsonStructure(dict[
            'bars' => dict['*' => vec['bar', 'foo']],
            0 => 'foo',
            1 => 'foobar',
            2 => 0,
            3 => 'baz',
            4 => 'barfoo',
            5 => 'numeric_keys',
        ]);
        // Wildcard (numeric keys)
        self::fails(
            () ==> $response->assertExactJsonStructure(dict[
                'numeric_keys' => dict['*' => vec['bar']],
                0 => 'foo',
                1 => 'foobar',
                2 => 0,
                3 => 'bars',
                4 => 'baz',
                5 => 'barfoo',
            ]),
        );
        $response->assertExactJsonStructure(dict[
            'numeric_keys' => dict['*' => vec['bar', 'foo']],
            0 => 'foo',
            1 => 'foobar',
            2 => 0,
            3 => 'bars',
            4 => 'baz',
            5 => 'barfoo',
        ]);
        // Nested after wildcard
        self::fails(
            () ==> $response->assertExactJsonStructure(dict[
                'baz' => dict['*' => dict[0 => 'foo', 'bar' => vec['foo']]],
                0 => 'foo',
                1 => 'foobar',
                2 => 0,
                3 => 'bars',
                4 => 'barfoo',
                5 => 'numeric_keys',
            ]),
        );
        $response->assertExactJsonStructure(dict[
            'baz' => dict['*' => dict[0 => 'foo', 'bar' => vec['foo', 'bar']]],
            0 => 'foo',
            1 => 'foobar',
            2 => 0,
            3 => 'bars',
            4 => 'barfoo',
            5 => 'numeric_keys',
        ]);
        // Wildcard (repeating structure) at root
        $response = self::single();
        self::fails(
            () ==> $response->assertExactJsonStructure(
                dict['*' => vec['foo', 'bar']],
            ),
        );
        $response->assertExactJsonStructure(
            dict['*' => vec['foo', 'bar', 'foobar', 'meta']],
        );
    }

    public function testAssertJsonCount(): void {
        $response = self::mixed();
        // With falsey key
        $response->assertJsonCount(1, '0');
        // With simple key
        $response->assertJsonCount(3, 'bars');
        // With nested key
        $response->assertJsonCount(1, 'barfoo.0.bar');
        $response->assertJsonCount(3, 'barfoo.2.bar');
        // Without structure
        self::single()->assertJsonCount(4);
    }

    public function testAssertJsonMissing(): void {
        self::fails(
            () ==> self::integers()->assertJsonMissing(dict['id' => 20]),
        );
    }

    public function testAssertJsonMissingExact(): void {
        $response = self::integers();
        $response->assertJsonMissingExact(dict['id' => 2]);
        // This is missing because bar has changed to baz
        $response->assertJsonMissingExact(dict['id' => 20, 'foo' => 'baz']);
    }

    public function testAssertJsonMissingExactCanFail(): void {
        self::fails(
            () ==> self::integers()->assertJsonMissingExact(dict['id' => 20]),
        );
    }

    public function testAssertJsonMissingExactCanFail2(): void {
        self::fails(
            () ==> self::integers()
                ->assertJsonMissingExact(dict['id' => 20, 'foo' => 'bar']),
        );
    }

    public function testAssertJsonMissingPath(): void {
        $response = self::mixed();
        // With simple key
        $response->assertJsonMissingPath('missing');
        // With nested key
        $response->assertJsonMissingPath('foobar.missing');
        $response->assertJsonMissingPath('numeric_keys.0');
    }

    public function testAssertJsonMissingPathCanFail(): void {
        self::fails(() ==> self::mixed()->assertJsonMissingPath('foo'));
    }

    public function testAssertJsonMissingPathCanFail2(): void {
        self::fails(
            () ==> self::mixed()->assertJsonMissingPath('foobar.foobar_foo'),
        );
    }

    public function testAssertJsonMissingPathCanFail3(): void {
        self::fails(
            () ==> self::mixed()->assertJsonMissingPath('numeric_keys.3'),
        );
    }

    public function testAssertJsonMissingPathWithWildcard(): void {
        $response = self::mixed();
        $response->assertJsonMissingPath('bars.*.missing');
        $response->assertJsonMissingPath('missing.*.bar');
        // A wildcard matches a single segment, so this must not match
        // "barfoo.*.bar.foo"...
        $response->assertJsonMissingPath('barfoo.*.foo');
    }

    public function testAssertJsonMissingPathWithTrailingWildcardCanFail(
    ): void {
        self::fails(() ==> self::mixed()->assertJsonMissingPath('bars.*'));
    }

    public function testAssertJsonMissingPathWithWildcardCanFail(): void {
        self::fails(() ==> self::mixed()->assertJsonMissingPath('bars.*.bar'));
    }

    public function testAssertJsonMissingPathWithWildcardCanFailWhenPresentOnSomeItems(
    ): void {
        self::fails(
            () ==> self::mixed()->assertJsonMissingPath('barfoo.*.bar.foo'),
        );
    }

    public function testAssertJsonMissingPaths(): void {
        self::mixed()->assertJsonMissingPaths(
            vec['foobar.missing', 'numeric_keys.0'],
        );
    }

    public function testAssertJsonMissingPathsCanFail(): void {
        self::fails(
            () ==> self::mixed()->assertJsonMissingPaths(
                vec['foo', 'foobar.missing'],
            ),
        );
    }

    public function testAssertJsonValidationErrors(): void {
        self::json(dict['status' => 'ok', 'errors' => dict['foo' => 'oops']])
            ->assertJsonValidationErrors('foo');
    }

    public function testAssertOnlyJsonValidationErrors(): void {
        $testResponse = self::json(dict[
            'status' => 'ok',
            'errors' => dict['foo' => 'oops', 'bar' => 'another oops'],
        ]);
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'bar\'',
            self::failure(
                () ==> $testResponse->assertOnlyJsonValidationErrors('foo'),
            ),
        );
        $testResponse->assertOnlyJsonValidationErrors(vec['foo', 'bar']);
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'bar\'',
            self::failure(
                () ==> $testResponse->assertOnlyJsonValidationErrors(
                    dict['foo' => 'oops'],
                ),
            ),
        );
        $testResponse->assertOnlyJsonValidationErrors(
            dict['foo' => 'oops', 'bar' => 'another oops'],
        );
    }

    public function testAssertJsonValidationErrorsUsingAssertOnlyInvalid(
    ): void {
        $testResponse = TestResponse::fromBaseResponse(
            (new Response('', 200, dict['Content-Type' => 'application/json']))
                ->setContent(\json_encode(dict[
                    'status' => 'ok',
                    'errors' => dict['foo' => 'oops', 'bar' => 'another oops'],
                ])),
        );
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'bar\'',
            self::failure(() ==> $testResponse->assertOnlyInvalid('foo')),
        );
        $testResponse->assertOnlyInvalid(vec['foo', 'bar']);
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'bar\'',
            self::failure(
                () ==> $testResponse->assertOnlyInvalid(dict['foo' => 'oops']),
            ),
        );
        $testResponse->assertOnlyInvalid(
            dict['foo' => 'oops', 'bar' => 'another oops'],
        );
    }

    public function testAssertSessionOnlyValidationErrorsUsingAssertOnlyInvalid(
    ): void {
        $testResponse = self::sessionResponse(self::storeWithErrors(dict[
            'first_name' => vec[
                'Your first name is required',
                'Your first name must be at least 1 character',
            ],
            'last_name' => vec['Your last name is required'],
        ]));
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'last_name\'',
            self::failure(
                () ==> $testResponse->assertOnlyInvalid('first_name'),
            ),
        );
        $testResponse->assertOnlyInvalid(vec['first_name', 'last_name']);
        self::assertStringStartsWith(
            'Response has unexpected validation errors: \'last_name\'',
            self::failure(
                () ==> $testResponse->assertOnlyInvalid(
                    dict['first_name' => 'required'],
                ),
            ),
        );
        $testResponse->assertOnlyInvalid(
            dict['first_name' => 'required', 'last_name' => 'required'],
        );
    }

    public function testAssertJsonValidationErrorsUsingAssertInvalid(): void {
        $testResponse = TestResponse::fromBaseResponse(
            (new Response('', 200, dict['Content-Type' => 'application/json']))
                ->setContent(\json_encode(
                    dict['status' => 'ok', 'errors' => dict['foo' => 'oops']],
                )),
        );
        $testResponse->assertInvalid('foo');
    }

    public function testAssertSessionValidationErrorsUsingAssertInvalid(
    ): void {
        $testResponse = self::sessionResponse(self::storeWithErrors(dict[
            'first_name' => vec[
                'Your first name is required',
                'Your first name must be at least 1 character',
            ],
        ]));
        $testResponse->assertValid('last_name');
        $testResponse->assertValid(vec['last_name']);
        $testResponse->assertInvalid();
        $testResponse->assertInvalid('first_name');
        $testResponse->assertInvalid(vec['first_name']);
        $testResponse->assertInvalid(dict['first_name' => 'required']);
        $testResponse->assertInvalid(dict['first_name' => 'character']);
    }

    public function testAssertSessionValidationErrorsUsingAssertValid(): void {
        self::sessionResponse(self::storeWithErrors(dict[]))->assertValid();
    }

    public function testAssertingKeyIsInvalidErrorMessage(): void {
        $store = self::arrayStore();
        $store->put('errors', new ViewErrorBag());
        $testResponse = self::sessionResponse($store);
        self::assertStringStartsWith(
            "Failed to find a validation error in session for key: 'input_name'",
            self::failure(
                () ==> $testResponse->assertInvalid(vec['input_name']),
            ),
        );
        self::assertStringStartsWith(
            "Failed to find a validation error in session for key: 'input_name'",
            self::failure(
                () ==> $testResponse->assertInvalid(
                    dict['input_name' => 'Expected error message.'],
                ),
            ),
        );
    }

    public function testInvalidWithListOfErrors(): void {
        $testResponse = self::sessionResponse(self::storeWithErrors(dict[
            'first_name' => vec[
                'Your first name is required',
                'Your first name must be at least 1 character',
            ],
        ]));
        $testResponse->assertInvalid(
            dict['first_name' => 'Your first name is required'],
        );
        $testResponse->assertInvalid(
            dict[
                'first_name' => 'Your first name must be at least 1 character',
            ],
        );
        $testResponse->assertInvalid(dict[
            'first_name' => vec[
                'Your first name is required',
                'Your first name must be at least 1 character',
            ],
        ]);
        self::assertStringStartsWith(
            "Failed to find a validation error for key and message: 'first_name' => 'FOO'",
            self::failure(
                () ==> $testResponse->assertInvalid(
                    dict[
                        'first_name' =>
                            vec['Your first name is required', 'FOO'],
                    ],
                ),
            ),
        );
    }

    public function testAssertJsonValidationErrorsCustomErrorsName(): void {
        self::json(dict['status' => 'ok', 'data' => dict['foo' => 'oops']])
            ->assertJsonValidationErrors('foo', 'data');
    }

    public function testAssertJsonValidationErrorsCustomNestedErrorsName(
    ): void {
        self::json(
            dict[
                'status' => 'ok',
                'data' => dict['errors' => dict['foo' => 'oops']],
            ],
        )
            ->assertJsonValidationErrors('foo', 'data.errors');
    }

    public function testAssertJsonValidationErrorsCanFail(): void {
        $response = self::json(
            dict['status' => 'ok', 'errors' => dict['foo' => 'oops']],
        );
        self::fails(() ==> $response->assertJsonValidationErrors('bar'));
    }

    public function testAssertJsonValidationErrorsCanFailWhenThereAreNoErrors(
    ): void {
        $response = self::json(dict['status' => 'ok']);
        self::fails(() ==> $response->assertJsonValidationErrors('bar'));
    }

    public function testAssertJsonValidationErrorsFailsWhenGivenAnEmptyArray(
    ): void {
        $response = self::json(dict['errors' => dict['foo' => 'oops']]);
        self::fails(() ==> $response->assertJsonValidationErrors(vec[]));
    }

    public function testAssertJsonValidationErrorsWithArray(): void {
        self::json(
            dict[
                'status' => 'ok',
                'errors' => dict['foo' => 'one', 'bar' => 'two'],
            ],
        )
            ->assertJsonValidationErrors(vec['foo', 'bar']);
    }

    public function testAssertJsonValidationErrorMessages(): void {
        self::json(dict['status' => 'ok', 'errors' => dict['key' => 'foo']])
            ->assertJsonValidationErrors(dict['key' => 'foo']);
    }

    public function testAssertJsonValidationErrorContainsMessages(): void {
        self::json(dict['status' => 'ok', 'errors' => dict['key' => 'foo bar']])
            ->assertJsonValidationErrors(dict['key' => 'foo']);
    }

    public function testAssertJsonValidationErrorMessagesCanFail(): void {
        $response = self::json(
            dict['status' => 'ok', 'errors' => dict['key' => 'foo']],
        );
        self::fails(
            () ==> $response->assertJsonValidationErrors(dict['key' => 'bar']),
        );
    }

    public function testAssertJsonValidationErrorMessageKeyCanFail(): void {
        $response = self::json(
            dict['status' => 'ok', 'errors' => dict['foo' => 'value']],
        );
        self::fails(
            () ==>
                $response->assertJsonValidationErrors(dict['bar' => 'value']),
        );
    }

    public function testAssertJsonValidationErrorMessagesMultipleMessages(
    ): void {
        self::json(
            dict[
                'status' => 'ok',
                'errors' => dict['one' => 'foo', 'two' => 'bar'],
            ],
        )
            ->assertJsonValidationErrors(dict['one' => 'foo', 'two' => 'bar']);
    }

    public function testAssertJsonValidationErrorMessagesMultipleMessagesCanFail(
    ): void {
        $response = self::json(
            dict[
                'status' => 'ok',
                'errors' => dict['one' => 'foo', 'two' => 'bar'],
            ],
        );
        self::fails(
            () ==> $response->assertJsonValidationErrors(
                dict['one' => 'foo', 'three' => 'baz'],
            ),
        );
    }

    public function testAssertJsonValidationErrorMessagesMixed(): void {
        self::json(
            dict[
                'status' => 'ok',
                'errors' => dict['one' => 'foo', 'two' => 'bar'],
            ],
        )
            ->assertJsonValidationErrors(dict['one' => 'foo', 0 => 'two']);
    }

    public function testAssertJsonValidationErrorMessagesMixedCanFail(): void {
        $response = self::json(
            dict[
                'status' => 'ok',
                'errors' => dict['one' => 'foo', 'two' => 'bar'],
            ],
        );
        self::fails(
            () ==> $response->assertJsonValidationErrors(
                dict['one' => 'taylor', 0 => 'otwell'],
            ),
        );
    }

    public function testAssertJsonValidationErrorMessagesMultipleErrors(
    ): void {
        self::json(dict[
            'status' => 'ok',
            'errors' => dict[
                'one' => vec['First error message.', 'Second error message.'],
            ],
        ])
            ->assertJsonValidationErrors(dict[
                'one' => vec['First error message.', 'Second error message.'],
            ]);
    }

    public function testAssertJsonValidationErrorMessagesMultipleErrorsCanFail(
    ): void {
        $response = self::json(dict[
            'status' => 'ok',
            'errors' => dict['one' => vec['First error message.']],
        ]);
        self::fails(
            () ==> $response->assertJsonValidationErrors(dict[
                'one' => vec['First error message.', 'Second error message.'],
            ]),
        );
    }

    private static function missingErrors(): TestResponse {
        return self::json(
            dict['errors' => dict['foo' => vec[], 'bar' => vec['one', 'two']]],
        );
    }

    public function testAssertJsonMissingValidationErrors(): void {
        self::missingErrors()->assertJsonMissingValidationErrors('baz');
        self::json(dict['foo' => 'bar'])->assertJsonMissingValidationErrors(
            'foo',
        );
    }

    public function testAssertJsonMissingValidationErrorsCanFail(): void {
        self::fails(
            () ==>
                self::missingErrors()->assertJsonMissingValidationErrors('foo'),
        );
    }

    public function testAssertJsonMissingValidationErrorsCanFail2(): void {
        self::fails(
            () ==>
                self::missingErrors()->assertJsonMissingValidationErrors('bar'),
        );
    }

    public function testAssertJsonMissingValidationErrorsCanFail3(): void {
        $response = self::json(
            dict['data' => dict['errors' => dict['foo' => vec['one']]]],
        );
        self::fails(
            () ==> $response->assertJsonMissingValidationErrors(
                'foo',
                'data.errors',
            ),
        );
    }

    public function testAssertJsonMissingValidationErrorsWithoutArgument(
    ): void {
        self::json(dict['status' => 'ok'])->assertJsonMissingValidationErrors();
    }

    public function testAssertJsonMissingValidationErrorsWithoutArgumentWhenErrorsIsEmpty(
    ): void {
        self::json(dict['status' => 'ok', 'errors' => vec[]])
            ->assertJsonMissingValidationErrors();
    }

    public function testAssertJsonMissingValidationErrorsWithoutArgumentCanFail(
    ): void {
        $response = self::json(dict['errors' => dict['foo' => vec[]]]);
        self::fails(() ==> $response->assertJsonMissingValidationErrors());
    }

    public function testAssertJsonMissingValidationErrorsOnInvalidJson(): void {
        $response = TestResponse::fromBaseResponse(
            (new Response())->setContent('~invalid json'),
        );
        self::fails(
            () ==> $response->assertJsonMissingValidationErrors(),
            'Invalid JSON was returned from the route.',
        );
    }

    public function testAssertJsonMissingValidationErrorsCustomErrorsName(
    ): void {
        self::json(dict['status' => 'ok', 'data' => dict['foo' => 'oops']])
            ->assertJsonMissingValidationErrors('bar', 'data');
    }

    public function testAssertJsonMissingValidationErrorsNestedCustomErrorsName1(
    ): void {
        self::json(
            dict[
                'status' => 'ok',
                'data' => dict['errors' => dict['foo' => 'oops']],
            ],
        )
            ->assertJsonMissingValidationErrors('bar', 'data.errors');
    }

    public function testAssertJsonMissingValidationErrorsNestedCustomErrorsName2(
    ): void {
        self::json(vec[])->assertJsonMissingValidationErrors(
            'bar',
            'data.errors',
        );
    }

    public function testAssertJsonIsArray(): void {
        self::single()->assertJsonIsArray();
    }

    public function testAssertJsonIsNotArray(): void {
        $response =
            TestResponse::fromBaseResponse(new Response(dict['foo' => 'bar']));
        self::fails(() ==> $response->assertJsonIsArray());
    }

    public function testAssertJsonIsObject(): void {
        TestResponse::fromBaseResponse(new Response(dict['foo' => 'bar']))
            ->assertJsonIsObject();
    }

    public function testAssertJsonIsNotObject(): void {
        self::fails(() ==> self::single()->assertJsonIsObject());
    }

    public function testAssertDownloadOffered(): void {
        TestResponse::fromBaseResponse(new Response(
            'Hello World',
            200,
            dict['Content-Disposition' => 'attachment; filename=file.txt'],
        ))
            ->assertDownload();
    }

    public function testAssertDownloadOfferedWithAFileName(): void {
        TestResponse::fromBaseResponse(new Response(
            'Hello World',
            200,
            dict['Content-Disposition' => 'attachment; filename = file.txt'],
        ))
            ->assertDownload('file.txt');
    }

    public function testAssertDownloadOfferedWithAFileNameWithSpacesInIt(
    ): void {
        TestResponse::fromBaseResponse(new Response(
            'Hello World',
            200,
            dict[
                'Content-Disposition' =>
                    'attachment; filename = "test file.txt"',
            ],
        ))
            ->assertDownload('test file.txt');
    }

    public function testJsonHelper(): void {
        $response = self::mixed();
        self::assertSame('foo', $response->json('foobar.foobar_foo'));
        // PHP's json_decode() of the content: integer keys, as the stub's.
        self::assertEquals(
            (new JsonSerializableMixedResourcesStub())->jsonSerialize(),
            $response->json(),
        );
    }

    public function testResponseCanBeReturnedAsCollection(): void {
        $response = self::mixed();
        self::assertInstanceOf(Collection::class, $response->collect());
        self::assertEquals(
            new Collection(
                (new JsonSerializableMixedResourcesStub())->jsonSerialize(),
            ),
            $response->collect(),
        );
        self::assertEquals(
            new Collection(dict['foobar_foo' => 'foo', 'foobar_bar' => 'bar']),
            $response->collect('foobar'),
        );
        self::assertEquals(
            new Collection(vec['bar']),
            $response->collect('foobar.foobar_bar'),
        );
        self::assertEquals(new Collection(), $response->collect('missing_key'));
    }

    public function testItCanBeTapped(): void {
        $response = TestResponse::fromBaseResponse(
            (new Response())->setContent('')->setStatusCode(418),
        );
        $response->tap($tapped ==> {
            self::assertInstanceOf(TestResponse::class, $tapped);
        })
            ->assertStatus(418);
    }

    public function testAssertPlainCookie(): void {
        TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value'),
            ),
        )
            ->assertPlainCookie('cookie-name', 'cookie-value');
    }

    private static function encrypter(): Encrypter {
        $encrypter = new Encrypter(Str\repeat('a', 16));
        Container::getInstance()->instance<EncrypterContract>($encrypter);
        return $encrypter;
    }

    public function testAssertCookie(): void {
        $encrypter = self::encrypter();
        $cookieName = 'cookie-name';
        $cookieValue = 'cookie-value';
        $encryptedValue = $encrypter->encrypt(
            CookieValuePrefix::create($cookieName, $encrypter->getKey()).
            $cookieValue,
            false,
        );
        TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie($cookieName, $encryptedValue),
            ),
        )
            ->assertCookie($cookieName, $cookieValue);
    }

    public function testAssertCookieExpired(): void {
        TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value', \time() - 5000),
            ),
        )
            ->assertCookieExpired('cookie-name');
    }

    public function testAssertSessionCookieExpiredDoesNotTriggerOnSessionCookies(
    ): void {
        $response = TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value', 0),
            ),
        );
        self::fails(() ==> $response->assertCookieExpired('cookie-name'));
    }

    public function testAssertCookieNotExpired(): void {
        TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value', \time() + 5000),
            ),
        )
            ->assertCookieNotExpired('cookie-name');
    }

    public function testAssertSessionCookieNotExpired(): void {
        TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value', 0),
            ),
        )
            ->assertCookieNotExpired('cookie-name');
    }

    public function testAssertCookieMissing(): void {
        TestResponse::fromBaseResponse(new Response())
            ->assertCookieMissing('cookie-name');
    }

    public function testAssertLocation(): void {
        $url = new UrlGenerator('http://localhost', Str\repeat('k', 32));
        Container::getInstance()->instance<UrlGenerator>($url);
        $response = TestResponse::fromBaseResponse(
            new RedirectResponse($url->to('https://foo.com')),
        );
        $response->assertLocation('https://foo.com');
        self::fails(() ==> $response->assertLocation('https://foo.net'));
    }

    public function testAssertRedirectContains(): void {
        $response = TestResponse::fromBaseResponse(
            (new Response('', 302))->withHeaders(
                dict['Location' => 'https://url.com'],
            ),
        );
        $response->assertRedirectContains('url.com');
        self::fails(() ==> $response->assertRedirectContains('url.net'));
    }

    public function testAssertHeaderContainsSuccess(): void {
        $base = new Response();
        $base->headers['X-Custom-Header'] = 'prefix-value-suffix';
        TestResponse::fromBaseResponse($base)
            ->assertHeaderContains('X-Custom-Header', 'value');
    }

    public function testAssertHeaderContainsFailure(): void {
        $base = new Response();
        $base->headers['X-Custom-Header'] = 'unrelated';
        self::fails(
            () ==> TestResponse::fromBaseResponse($base)
                ->assertHeaderContains('X-Custom-Header', 'value'),
            'Header [X-Custom-Header] was found, but [unrelated] does not contain [value].',
        );
    }

    public function testAssertRedirect(): void {
        TestResponse::fromBaseResponse(
            (new Response('', 302))->withHeaders(
                dict['Location' => 'https://url.com'],
            ),
        )
            ->assertRedirect();
    }

    public function testAssertRedirectBack(): void {
        $store = self::arrayStore();
        $store->setPreviousUrl('http://localhost/previous');
        $url = new UrlGenerator('http://localhost', Str\repeat('k', 32));
        Container::getInstance()->instance<UrlGenerator>($url);
        $response = self::sessionResponse(
            $store,
            (new Response('', 302))
                ->withHeaders(dict['Location' => 'http://localhost/previous']),
        );
        $response->assertRedirectBack();
        $store->setPreviousUrl('http://localhost/other');
        self::fails(() ==> $response->assertRedirectBack());
    }

    public function testGetDecryptedCookie(): void {
        $response = TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie('cookie-name', 'cookie-value'),
            ),
        );
        $cookie = $response->getCookie('cookie-name', false);
        self::assertInstanceOf(Cookie::class, $cookie);
        self::assertSame('cookie-name', $cookie?->getName());
        self::assertSame('cookie-value', $cookie?->getValue());
    }

    public function testAssertSessionHasErrors(): void {
        self::sessionResponse(
            self::storeWithErrors(dict['foo' => vec['foo is required']]),
        )
            ->assertSessionHasErrors(vec['foo']);
    }

    public function testAssertSessionDoesntHaveErrors(): void {
        $response = self::sessionResponse(
            self::storeWithErrors(dict['foo' => vec['foo is required']]),
        );
        self::fails(
            () ==> $response->assertSessionDoesntHaveErrors(vec['foo']),
        );
    }

    public function testAssertSessionHasNoErrors(): void {
        $store = self::arrayStore();
        $errorBag = new ViewErrorBag();
        $store->put('errors', $errorBag);
        $errorBag->put(
            'default',
            new MessageBag(dict['foo' => vec['foo is required']]),
        );
        $errorBag->put(
            'some-other-bag',
            new MessageBag(dict['bar' => vec['bar is required']]),
        );
        $response = self::sessionResponse($store);
        $message = self::failure(() ==> $response->assertSessionHasNoErrors());
        self::assertStringContainsString('foo is required', $message);
        self::assertStringContainsString('bar is required', $message);
    }

    public function testAssertSessionHas(): void {
        $store = self::arrayStore();
        $store->put('foo', 'value');
        $store->put('bar', 'value');
        $response = self::sessionResponse($store);
        $response->assertSessionHas('foo');
        $response->assertSessionHas('bar');
        $response->assertSessionHas(vec['foo', 'bar']);
    }

    public function testAssertSessionHasAllWithValues(): void {
        $store = self::arrayStore();
        $store->put('foo', 'apple');
        $store->put('bar', 'banana');
        self::sessionResponse($store)
            ->assertSessionHasAll(dict['foo' => 'apple', 'bar' => 'banana']);
    }

    public function testAssertSessionHasAllWithMixedKeys(): void {
        $store = self::arrayStore();
        $store->put('foo', 'apple');
        $store->put('bar', 'banana');
        $store->put('baz', 'cherry');
        self::sessionResponse($store)->assertSessionHasAll(
            dict[0 => 'baz', 'foo' => 'apple', 'bar' => 'banana'],
        );
    }

    public function testAssertSessionHasAllWithClosures(): void {
        $store = self::arrayStore();
        $store->put('foo', 'apple');
        $store->put('bar', 'banana');
        self::sessionResponse($store)->assertSessionHasAll(dict[
            'foo' => $value ==> $value === 'apple',
            'bar' => 'banana',
        ]);
    }

    public function testAssertSessionMissing(): void {
        $store = self::arrayStore();
        $store->put('foo', 'value');
        self::fails(
            () ==> self::sessionResponse($store)->assertSessionMissing('foo'),
        );
    }

    public function testAssertSessionMissingValueIsPresent(): void {
        foreach (vec['foo', vec['foo', 'bar']] as $key) {
            $store = self::arrayStore();
            $store->put('foo', 'goodvalue');
            self::fails(
                () ==> self::sessionResponse($store)
                    ->assertSessionMissing($key, 'goodvalue'),
            );
        }
    }

    public function testAssertSessionMissingValueIsPresentClosure(): void {
        $store = self::arrayStore();
        $store->put('foo', 'goodvalue');
        self::fails(
            () ==> self::sessionResponse($store)
                ->assertSessionMissing(
                    'foo',
                    $value ==> $value === 'goodvalue',
                ),
        );
    }

    public function testAssertSessionMissingValueIsMissing(): void {
        $store = self::arrayStore();
        $store->put('foo', 'goodvalue');
        self::sessionResponse($store)->assertSessionMissing('foo', 'badvalue');
    }

    public function testAssertSessionMissingValueIsMissingClosure(): void {
        $store = self::arrayStore();
        $store->put('foo', 'goodvalue');
        self::sessionResponse($store)
            ->assertSessionMissing('foo', $value ==> $value === 'badvalue');
    }

    public function testAssertSessionHasInput(): void {
        $store = self::arrayStore();
        $store->put('_old_input', dict['foo' => 'value', 'bar' => 'value']);
        $response = self::sessionResponse($store);
        $response->assertSessionHasInput('foo');
        $response->assertSessionHasInput('foo', 'value');
        $response->assertSessionHasInput('bar');
        $response->assertSessionHasInput('bar', 'value');
        $response->assertSessionHasInput(vec['foo', 'bar']);
        $response->assertSessionHasInput('foo', $value ==> $value === 'value');
    }

    public function testAssertSessionMissingInput(): void {
        $store = self::arrayStore();
        $store->put('_old_input', dict['foo' => 'value']);
        $response = self::sessionResponse($store);
        $response->assertSessionMissingInput('bar');
        $response->assertSessionMissingInput(vec['bar', 'baz']);
    }

    public function testGetEncryptedCookie(): void {
        $encrypter = self::encrypter();
        $cookieName = 'cookie-name';
        $cookieValue = 'cookie-value';
        $encryptedValue = $encrypter->encrypt(
            CookieValuePrefix::create($cookieName, $encrypter->getKey()).
            $cookieValue,
            false,
        );
        $response = TestResponse::fromBaseResponse(
            (new Response())->withCookie(
                new Cookie($cookieName, $encryptedValue),
            ),
        );
        $cookie = $response->getCookie($cookieName);
        self::assertInstanceOf(Cookie::class, $cookie);
        self::assertEquals($cookieName, $cookie?->getName());
        self::assertEquals($cookieValue, $cookie?->getValue());
    }

    public function testHandledExceptionIsIncludedInAssertionFailure(): void {
        $response = TestResponse::fromBaseResponse(new Response('', 500))
            ->withExceptions(
                new LoggedExceptionCollection(
                    vec[new \Exception('Unexpected exception.')],
                ),
            );
        self::assertMatchesRegularExpression(
            '/Expected response status code \[200\] but received 500.*Exception: Unexpected exception/s',
            self::failure(() ==> $response->assertStatus(200)),
        );
    }

    public function testValidationErrorsAreIncludedInAssertionFailure(): void {
        $redirect = (new RedirectResponse('/'))
            ->setSession(new Store('test-session', new NullSessionHandler()));
        $redirect->withErrors(dict[
            'first_name' => 'The first name field is required.',
            'last_name' => 'The last name field is required.',
        ]);
        $response = TestResponse::fromBaseResponse($redirect);
        self::assertMatchesRegularExpression(
            '/Expected response status code \[200\] but received 302.*The first name field is required.*The last name field is required/s',
            self::failure(() ==> $response->assertStatus(200)),
        );
    }

    public function testJsonErrorsAreIncludedInAssertionFailure(): void {
        $response = TestResponse::fromBaseResponse(new JsonResponse(
            dict[
                'errors' => dict[
                    'first_name' => vec['The first name field is required.'],
                    'last_name' => vec['The last name field is required.'],
                ],
            ],
            422,
        ));
        self::assertMatchesRegularExpression(
            '/Expected response status code \[200\] but received 422.*The first name field is required.*The last name field is required/s',
            self::failure(() ==> $response->assertStatus(200)),
        );
    }

    public function testItHandlesFalseJson(): void {
        $response = TestResponse::fromBaseResponse(
            new Response(
                false,
                422,
                dict['Content-Type' => 'application/json'],
            ),
        );
        self::fails(
            () ==> $response->assertStatus(200),
            'Expected response status code [200] but received 422.',
        );
    }
}

final class MockView implements View {
    public function __construct(
        private string $name,
        private dict<string, mixed> $data,
        private string $rendered,
    ) {}

    public function name(): string {
        return $this->name;
    }

    public function with(ViewWith $key, mixed $value = null): this {
        if ($key is string) $this->data[$key] = $value;
        else
            foreach ($key as $k => $v)
                $this->data[$k] = $v;
        return $this;
    }

    public function getData(): dict<string, mixed> {
        return $this->data;
    }

    public async function render(): Awaitable<string> {
        return $this->rendered;
    }
}

final class JsonSerializableMixedResourcesStub implements \JsonSerializable {
    public function jsonSerialize(): dict<arraykey, mixed> {
        return dict[
            'foo' => 'bar',
            'foobar' => dict['foobar_foo' => 'foo', 'foobar_bar' => 'bar'],
            0 => vec['foo'],
            'bars' => vec[
                dict['bar' => 'foo 0', 'foo' => 'bar 0'],
                dict['bar' => 'foo 1', 'foo' => 'bar 1'],
                dict['bar' => 'foo 2', 'foo' => 'bar 2'],
            ],
            'baz' => vec[
                dict[
                    'foo' => 'bar 0',
                    'bar' => dict['foo' => 'bar 0', 'bar' => 'foo 0'],
                ],
                dict[
                    'foo' => 'bar 1',
                    'bar' => dict['foo' => 'bar 1', 'bar' => 'foo 1'],
                ],
            ],
            'barfoo' => vec[
                dict['bar' => dict['bar' => 'foo 0']],
                dict['bar' => dict['bar' => 'foo 0', 'foo' => 'foo 0']],
                dict[
                    'bar' => dict[
                        'foo' => 'bar 0',
                        'bar' => 'foo 0',
                        'rab' => 'rab 0',
                    ],
                ],
            ],
            'numeric_keys' => dict[
                2 => dict['bar' => 'foo 0', 'foo' => 'bar 0'],
                3 => dict['bar' => 'foo 1', 'foo' => 'bar 1'],
                4 => dict['bar' => 'foo 2', 'foo' => 'bar 2'],
            ],
        ];
    }
}

final class JsonSerializableSingleResourceStub implements \JsonSerializable {
    public function jsonSerialize(): vec<dict<string, mixed>> {
        return vec[
            dict[
                'foo' => 'foo 0',
                'bar' => 'bar 0',
                'foobar' => 'foobar 0',
                'meta' => vec[],
            ],
            dict[
                'foo' => 'foo 1',
                'bar' => 'bar 1',
                'foobar' => 'foobar 1',
                'meta' => null,
            ],
            dict[
                'foo' => 'foo 2',
                'bar' => 'bar 2',
                'foobar' => 'foobar 2',
                'meta' => vec[],
            ],
            dict[
                'foo' => 'foo 3',
                'bar' => 'bar 3',
                'foobar' => 'foobar 3',
                'meta' => null,
            ],
        ];
    }
}

final class JsonSerializableSingleResourceWithIntegersStub
    implements \JsonSerializable {
    public function jsonSerialize(): vec<dict<string, mixed>> {
        return vec[
            dict['id' => 10, 'foo' => 'bar'],
            dict['id' => 20, 'foo' => 'bar'],
            dict['id' => 30, 'foo' => 'bar'],
        ];
    }
}

final class JsonSerializableSingleResourceWithUnicodeStub
    implements \JsonSerializable {
    public function jsonSerialize(): vec<dict<string, mixed>> {
        return vec[
            dict['id' => 10, 'foo' => 'bar'],
            dict['id' => 20, 'foo' => 'Привет'],
            dict['id' => 30, 'foo' => 'Мир'],
        ];
    }
}

<<__EntryPoint>>
async function laravel_testing_test_response_test(): Awaitable<void> {
    await (new TestResponseTest())->run();
}
