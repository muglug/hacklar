namespace Illuminate\Testing;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Http\Cookie;
use type Illuminate\Container\Container as ServiceContainer;
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Contracts\Routing\UrlControllerAction;
use type Illuminate\Contracts\View\View;
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{RedirectResponse, Request, Response};
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Session\Store;
use type Illuminate\Support\{Arr, Collection, ViewErrorBag};
use type Illuminate\Testing\Constraints\{SeeInHtml, SeeInOrder};
use type Illuminate\Testing\Fluent\AssertableJson;
use type Illuminate\Testing\TestResponseAssert as PHPUnit;

// What assertSee() and its siblings look for: one value or several.
case type SeeValues = string | vec<string>;

// assertJson()'s expectation: a subset of the JSON, or a callback over an
// AssertableJson.
case type JsonAssertion = KeyedContainer<arraykey, mixed>
| (function(AssertableJson): mixed);

// Expected validation errors: one key, or keys (list entries) and keys
// with their expected messages.
case type ErrorKeys = string | KeyedContainer<arraykey, mixed>;

// What a view or session value is checked against: the value itself, or
// a callback it must pass (models and other objects are checked with a
// callback, such as $actual ==> $model->is($actual)).
case type ExpectedValue = null
    | bool
    | int
    | float
    | string
    | KeyedContainer<arraykey, mixed>
    | (function(mixed): bool);

// assertViewHas() and assertSessionHas() take one key or a dict of keys.
case type ExpectedKeys = string | KeyedContainer<arraykey, ExpectedValue>;

/**
 * Laravel's TestResponse over this project's Illuminate\Http\Response.
 * Hack differences:
 * - Laravel forwards unknown methods and properties to the response with
 *   __call and __get; here the response is $baseResponse, and the Symfony
 *   status predicates (isSuccessful(), isRedirect() and the rest),
 *   getStatusCode(), getContent() and headers() are explicit methods.
 * - Expected values that may be callbacks are case types, as Hack cannot
 *   call a value of unknown type.
 * - Laravel reads the session from the container's session store; here a
 *   session is built per request, so session() is the request's.
 * - View data is the view's data and the factory's shared data, without
 *   rendering Renderable values, since View::gatherData() awaits.
 * - URLs resolve through the global container's UrlGenerator, and route
 *   names through its Application, where Laravel calls the url() and
 *   route() helpers.
 * - ArrayAccess is the plain offset*() methods. Macros, dd*() and
 *   streamed JSON responses are not ported.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class TestResponse {
    use Concerns\AssertsStatusCodes;
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Support\Traits\Tappable;

    public LoggedExceptionCollection $exceptions;
    protected ?string $streamedContent = null;
    protected ?AssertableJsonString $decodedResponseJson = null;

    public function __construct(
        public Response $baseResponse,
        public ?Request $baseRequest = null,
    ) {
        $this->exceptions = new LoggedExceptionCollection();
    }

    public static function fromBaseResponse(
        Response $response,
        ?Request $request = null,
    ): TestResponse {
        return new TestResponse($response, $request);
    }

    public function getStatusCode(): int {
        return $this->baseResponse->getStatusCode();
    }

    public function status(): int {
        return $this->baseResponse->status();
    }

    public function getContent(): string {
        return $this->baseResponse->getContent();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function content(): string {
        return $this->baseResponse->content();
    }

    // The response's headers, keyed by their stored names.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function headers(): dict<string, string> {
        return $this->baseResponse->headers;
    }

    public function isSuccessful(): bool {
        $status = $this->getStatusCode();
        return $status >= 200 && $status < 300;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isOk(): bool {
        return $this->getStatusCode() === 200;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isRedirection(): bool {
        $status = $this->getStatusCode();
        return $status >= 300 && $status < 400;
    }

    // Symfony's isRedirect: a redirect status, to the location if given.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function isRedirect(?string $location = null): bool {
        return C\contains(vec[201, 301, 302, 303, 307, 308], $this->status()) &&
            ($location is null || $location === $this->header('Location'));
    }

    public function isClientError(): bool {
        $status = $this->getStatusCode();
        return $status >= 400 && $status < 500;
    }

    public function isServerError(): bool {
        $status = $this->getStatusCode();
        return $status >= 500 && $status < 600;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotFound(): bool {
        return $this->getStatusCode() === 404;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isForbidden(): bool {
        return $this->getStatusCode() === 403;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isEmpty(): bool {
        return C\contains(vec[204, 304], $this->getStatusCode());
    }

    // A header's value, matched case-insensitively.
    public function header(string $name, ?string $default = null): ?string {
        $wanted = Str\lowercase($name);
        foreach ($this->baseResponse->headers as $key => $value) {
            if (Str\lowercase($key) === $wanted) return $value;
        }
        return $default;
    }

    public function hasHeader(string $name): bool {
        return $this->header($name) is nonnull;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSuccessful(): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->isSuccessful(),
            $this->statusMessageWithDetails(
                '>=200, <300',
                $this->getStatusCode(),
            ),
        );
        return $this;
    }

    public function assertSuccessfulPrecognition(): this {
        $this->assertNoContent();
        PHPUnit::withResponse($this)->assertTrue(
            $this->hasHeader('Precognition-Success'),
            'Header [Precognition-Success] not present on response.',
        );
        PHPUnit::withResponse($this)->assertSame(
            'true',
            $this->header('Precognition-Success'),
            'The Precognition-Success header was found, but the value is not `true`.',
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertClientError(): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->isClientError(),
            $this->statusMessageWithDetails(
                '>=400, < 500',
                $this->getStatusCode(),
            ),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertServerError(): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->isServerError(),
            $this->statusMessageWithDetails(
                '>=500, < 600',
                $this->getStatusCode(),
            ),
        );
        return $this;
    }

    public function assertStatus(int $status): this {
        $actual = $this->getStatusCode();
        $message = $this->statusMessageWithDetails((string)$status, $actual);
        PHPUnit::withResponse($this)->assertSame($status, $actual, $message);
        return $this;
    }

    protected function statusMessageWithDetails(
        string $expected,
        int $actual,
    ): string {
        return 'Expected response status code ['.
            $expected.
            '] but received '.
            (string)$actual.
            '.';
    }

    private function assertIsRedirect(): void {
        PHPUnit::withResponse($this)->assertTrue(
            $this->isRedirect(),
            $this->statusMessageWithDetails(
                '201, 301, 302, 303, 307, 308',
                $this->getStatusCode(),
            ),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertRedirect(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $uri = null,
    ): this {
        $this->assertIsRedirect();
        if ($uri is nonnull) $this->assertLocation($uri);
        return $this;
    }

    public function assertRedirectContains(string $uri): this {
        $this->assertIsRedirect();
        $location = $this->header('Location') ?? '';
        PHPUnit::withResponse($this)->assertTrue(
            Str\contains($location, $uri),
            'Redirect location ['.$location.'] does not contain ['.$uri.'].',
        );
        return $this;
    }

    public function assertRedirectBack(): this {
        $this->assertIsRedirect();
        $request = $this->baseRequest;
        invariant($request is nonnull, 'The response has no request.');
        $this->assertLocation(UrlGenerator::previous($request));
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertRedirectBackWithErrors(
        ErrorKeys $keys = vec[],
        ?string $format = null,
        string $errorBag = 'default',
    ): this {
        $this->assertRedirectBack();
        $this->assertSessionHasErrors($keys, $format, $errorBag);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertRedirectBackWithoutErrors(): this {
        $this->assertRedirectBack();
        $this->assertSessionHasNoErrors();
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertRedirectToRoute(
        string $name,
        dict<string, string> $parameters = dict[],
    ): this {
        $uri = self::application()->route($name, $parameters);
        $this->assertIsRedirect();
        $this->assertLocation($uri);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertRedirectToSignedRoute(
        ?string $name = null,
        dict<string, string> $parameters = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $absolute = true,
    ): this {
        $uri = $name is null
            ? null
            : self::application()->route($name, $parameters);
        $this->assertIsRedirect();
        $request = Request::create($this->header('Location') ?? '');
        PHPUnit::withResponse($this)->assertTrue(
            $request->hasValidSignature(self::urls(), $absolute),
            'The response is not a redirect to a signed route.',
        );
        if ($uri is nonnull) {
            $expectedUri = Str\trim_right(
                $request->fullUrlWithQuery(
                    dict['signature' => null, 'expires' => null],
                ),
                '?',
            );
            PHPUnit::withResponse($this)
                ->assertEquals(self::urls()->to($uri), $expectedUri);
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertRedirectToAction(
        UrlControllerAction $name,
        dict<string, string> $parameters = dict[],
    ): this {
        $uri = self::application()->action($name, $parameters);
        $this->assertIsRedirect();
        $this->assertLocation($uri);
        return $this;
    }

    public function assertHeader(
        string $headerName,
        ?string $value = null,
    ): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->hasHeader($headerName),
            'Header ['.$headerName.'] not present on response.',
        );
        $actual = $this->header($headerName) ?? '';
        if ($value is nonnull)
            PHPUnit::withResponse($this)->assertEqualsIgnoringCase(
                $value,
                $actual,
                'Header ['.
                $headerName.
                '] was found, but value ['.
                $actual.
                '] does not match ['.
                $value.
                '].',
            );
        return $this;
    }

    public function assertHeaderContains(
        string $headerName,
        string $value,
    ): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->hasHeader($headerName),
            'Header ['.$headerName.'] not present on response.',
        );
        $actual = $this->header($headerName, '') ?? '';
        PHPUnit::withResponse($this)->assertTrue(
            Str\contains($actual, $value),
            'Header ['.
            $headerName.
            '] was found, but ['.
            $actual.
            '] does not contain ['.
            $value.
            '].',
        );
        return $this;
    }

    public function assertHeaderMissing(string $headerName): this {
        PHPUnit::withResponse($this)->assertFalse(
            $this->hasHeader($headerName),
            'Unexpected header ['.$headerName.'] is present on response.',
        );
        return $this;
    }

    public function assertLocation(string $uri): this {
        $urls = self::urls();
        PHPUnit::withResponse($this)->assertEquals(
            $urls->to($uri),
            $urls->to($this->header('Location', '') ?? ''),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertDownload(?string $filename = null): this {
        $contentDisposition =
            Str\split($this->header('content-disposition', '') ?? '', ';');
        $disposition = Str\trim($contentDisposition[0]);
        if ($disposition !== 'attachment')
            PHPUnit::withResponse($this)->fail(
                "Response does not offer a file download.\nDisposition [".
                $disposition.
                '] found in header, [attachment] expected.',
            );
        if ($filename is null) {
            PHPUnit::withResponse($this)->assertTrue(true);
            return $this;
        }
        $parameter = $contentDisposition[1] ?? null;
        $message = 'Expected file ['.
            $filename.
            '] is not present in Content-Disposition header.';
        if ($parameter is null) PHPUnit::withResponse($this)->fail($message);
        $parts = Str\split($parameter, '=');
        $name = Str\trim($parts[0]);
        if ($name !== 'filename')
            PHPUnit::withResponse($this)->fail(
                "Unsupported Content-Disposition header provided.\nDisposition [".
                $name.
                '] found in header, [filename] expected.',
            );
        PHPUnit::withResponse($this)->assertSame(
            $filename,
            C\contains_key($parts, 1) ? Str\trim($parts[1], " \"'") : '',
            $message,
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertPlainCookie(
        string $cookieName,
        ?string $value = null,
    ): this {
        $this->assertCookie($cookieName, $value, false);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertCookie(
        string $cookieName,
        ?string $value = null,
        bool $encrypted = true,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $unserialize = false,
    ): this {
        $cookie = $this->getCookie(
            $cookieName,
            $encrypted && $value is nonnull,
            $unserialize,
        );
        PHPUnit::withResponse($this)->assertNotNull(
            $cookie,
            'Cookie ['.$cookieName.'] not present on response.',
        );
        if ($cookie is null || $value is null) return $this;
        $cookieValue = $cookie->getValue() ?? '';
        PHPUnit::withResponse($this)->assertEquals(
            $value,
            $cookieValue,
            'Cookie ['.
            $cookieName.
            '] was found, but value ['.
            $cookieValue.
            '] does not match ['.
            $value.
            '].',
        );
        return $this;
    }

    public function assertCookieExpired(string $cookieName): this {
        $cookie = $this->getCookie($cookieName, false);
        PHPUnit::withResponse($this)->assertNotNull(
            $cookie,
            'Cookie ['.$cookieName.'] not present on response.',
        );
        $expires = ($cookie as nonnull)->getExpiresTime();
        PHPUnit::withResponse($this)->assertTrue(
            $expires !== 0 && $expires < \time(),
            'Cookie ['.
            $cookieName.
            '] is not expired, it expires at ['.
            self::formatTime($expires).
            '].',
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertCookieNotExpired(string $cookieName): this {
        $cookie = $this->getCookie($cookieName, false);
        PHPUnit::withResponse($this)->assertNotNull(
            $cookie,
            'Cookie ['.$cookieName.'] not present on response.',
        );
        $expires = ($cookie as nonnull)->getExpiresTime();
        PHPUnit::withResponse($this)->assertTrue(
            $expires === 0 || $expires > \time(),
            'Cookie ['.
            $cookieName.
            '] is expired, it expired at ['.
            self::formatTime($expires).
            '].',
        );
        return $this;
    }

    private static function formatTime(int $timestamp): string {
        return (string)\date('Y-m-d H:i:s', $timestamp);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertCookieMissing(string $cookieName): this {
        PHPUnit::withResponse($this)->assertNull(
            $this->getCookie($cookieName, false),
            'Cookie ['.$cookieName.'] is present on response.',
        );
        return $this;
    }

    // The response's cookie of that name, decrypted with the container's
    // encrypter when asked.
    public function getCookie(
        string $cookieName,
        bool $decrypt = true,
        bool $unserialize = false,
    ): ?Cookie {
        foreach ($this->cookies() as $cookie) {
            if ($cookie->getName() !== $cookieName) continue;
            if (!$decrypt) return $cookie;
            $decrypted = ServiceContainer::getInstance()
                ->get<Encrypter>()
                ->decrypt($cookie->getValue() ?? '', $unserialize);
            return new Cookie(
                $cookie->getName(),
                CookieValuePrefix::remove((string)($decrypted as ?arraykey)),
                $cookie->getExpiresTime(),
                $cookie->getPath(),
                $cookie->getDomain(),
                $cookie->isSecure(),
                $cookie->isHttpOnly(),
                $cookie->isRaw(),
                $cookie->getSameSite(),
                $cookie->isPartitioned(),
            );
        }
        return null;
    }

    // The cookies the response sets, from its Set-Cookie lines. Laravel
    // reads the response's Cookie objects; parsing a line back would take
    // the expiry from Max-Age against the wall clock, which can land a
    // second late, so the absolute Expires attribute is used instead.
    public function cookies(): vec<Cookie> {
        $lines = vec[];
        foreach ($this->baseResponse->headers as $key => $value) {
            if (Str\lowercase($key) === 'set-cookie') $lines[] = $value;
        }
        return Vec\map(
            Vec\concat($lines, $this->baseResponse->additionalCookies),
            $line ==> Cookie::fromString(
                Str\join(
                    Vec\filter(
                        Str\split($line, ';'),
                        $part ==>
                            !Str\starts_with_ci(Str\trim($part), 'max-age='),
                    ),
                    ';',
                ),
            ),
        );
    }

    public function assertContent(string $value): this {
        PHPUnit::withResponse($this)->assertSame($value, $this->getContent());
        return $this;
    }

    public function assertStreamed(): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->baseResponse->getCallback() is nonnull,
            'Expected the response to be streamed, but it wasn\'t.',
        );
        return $this;
    }

    public function assertNotStreamed(): this {
        PHPUnit::withResponse($this)->assertTrue(
            $this->baseResponse->getCallback() is null,
            'Response was unexpectedly streamed.',
        );
        return $this;
    }

    public function assertStreamedContent(string $value): this {
        PHPUnit::withResponse($this)
            ->assertSame($value, $this->streamedContent());
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertStreamedJsonContent(mixed $value): this {
        return $this->assertStreamedContent(\json_encode($value) as string);
    }

    private static function escapeValues(
        SeeValues $value,
        bool $escape,
    ): vec<string> {
        $values = $value is string ? vec[$value] : $value;
        return
            $escape ? Vec\map($values, $v ==> \HackCompat\View\e($v)) : $values;
    }

    public function assertSee(SeeValues $value, bool $escape = true): this {
        foreach (self::escapeValues($value, $escape) as $item)
            PHPUnit::withResponse($this)
                ->assertStringContainsString($item, $this->getContent());
        return $this;
    }

    public function assertSeeHtml(SeeValues $value): this {
        return $this->assertSee($value, false);
    }

    public function assertSeeInOrder(
        vec<string> $values,
        bool $escape = true,
    ): this {
        PHPUnit::withResponse($this)->assertThat(
            self::escapeValues($values, $escape),
            new SeeInOrder($this->getContent()),
        );
        return $this;
    }

    public function assertSeeHtmlInOrder(vec<string> $values): this {
        return $this->assertSeeInOrder($values, false);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function assertSeeText(SeeValues $value, bool $escape = true): this {
        PHPUnit::withResponse($this)->assertThat(
            self::escapeValues($value, $escape),
            new SeeInHtml($this->getContent()),
        );
        return $this;
    }

    public function assertSeeTextInOrder(
        vec<string> $values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $escape = true,
    ): this {
        PHPUnit::withResponse($this)->assertThat(
            self::escapeValues($values, $escape),
            new SeeInHtml($this->getContent(), true),
        );
        return $this;
    }

    public function assertDontSee(SeeValues $value, bool $escape = true): this {
        foreach (self::escapeValues($value, $escape) as $item)
            PHPUnit::withResponse($this)
                ->assertStringNotContainsString($item, $this->getContent());
        return $this;
    }

    public function assertDontSeeHtml(SeeValues $value): this {
        return $this->assertDontSee($value, false);
    }

    public function assertDontSeeText(
        SeeValues $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $escape = true,
    ): this {
        PHPUnit::withResponse($this)->assertThat(
            self::escapeValues($value, $escape),
            new SeeInHtml($this->getContent(), false, true),
        );
        return $this;
    }

    public function assertJson(
        JsonAssertion $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): this {
        $json = $this->decodeResponseJson();
        if ($value is KeyedContainer<_, _>) {
            $json->assertSubset($value, $strict);
        } else {
            $assert = AssertableJson::fromAssertableJsonString($json);
            $value($assert);
            if (Arr::isAssoc($assert->toArray())) $assert->interacted();
        }
        return $this;
    }

    public function assertJsonPath(
        string $path,
        JsonPathExpectation $expect,
    ): this {
        $this->decodeResponseJson()->assertPath($path, $expect);
        return $this;
    }

    public function assertJsonPaths(
        KeyedContainer<string, JsonPathExpectation> $paths,
    ): this {
        foreach ($paths as $path => $expected)
            $this->assertJsonPath($path, $expected);
        return $this;
    }

    public function assertJsonPathsCanonicalizing(
        KeyedContainer<string, KeyedContainer<arraykey, mixed>> $paths,
    ): this {
        foreach ($paths as $path => $expected)
            $this->assertJsonPathCanonicalizing($path, $expected);
        return $this;
    }

    public function assertJsonPathCanonicalizing(
        string $path,
        KeyedContainer<arraykey, mixed> $expect,
    ): this {
        $this->decodeResponseJson()->assertPathCanonicalizing($path, $expect);
        return $this;
    }

    public function assertExactJson(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $this->decodeResponseJson()->assertExact($data);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertSimilarJson(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $this->decodeResponseJson()->assertSimilar($data);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertJsonFragments(
        Traversable<KeyedContainer<arraykey, mixed>> $data,
    ): this {
        foreach ($data as $fragment)
            $this->assertJsonFragment($fragment);
        return $this;
    }

    public function assertJsonFragment(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $this->decodeResponseJson()->assertFragment($data);
        return $this;
    }

    public function assertJsonMissing(
        KeyedContainer<arraykey, mixed> $data,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $exact = false,
    ): this {
        $this->decodeResponseJson()->assertMissing($data, $exact);
        return $this;
    }

    public function assertJsonMissingExact(
        KeyedContainer<arraykey, mixed> $data,
    ): this {
        $this->decodeResponseJson()->assertMissingExact($data);
        return $this;
    }

    public function assertJsonMissingPath(string $path): this {
        $this->decodeResponseJson()->assertMissingPath($path);
        return $this;
    }

    public function assertJsonMissingPaths(Traversable<string> $paths): this {
        foreach ($paths as $path)
            $this->assertJsonMissingPath($path);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertJsonStructure(
        ?KeyedContainer<arraykey, mixed> $structure = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?KeyedContainer<arraykey, mixed> $responseData = null,
    ): this {
        $this->decodeResponseJson()->assertStructure($structure, $responseData);
        return $this;
    }

    public function assertExactJsonStructure(
        ?KeyedContainer<arraykey, mixed> $structure = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?KeyedContainer<arraykey, mixed> $responseData = null,
    ): this {
        $this->decodeResponseJson()
            ->assertStructure($structure, $responseData, true);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertJsonCount(int $count, ?string $key = null): this {
        $this->decodeResponseJson()->assertCount($count, $key);
        return $this;
    }

    // The expected error keys, and each one's expected messages.
    private static function errorExpectations(
        ?ErrorKeys $errors,
    ): vec<(string, vec<string>)> {
        if ($errors is null) return vec[];
        if ($errors is string) return vec[tuple($errors, vec[])];
        $expected = vec[];
        foreach ($errors as $key => $value) {
            if ($key is int) {
                $expected[] = tuple((string)($value as arraykey), vec[]);
                continue;
            }
            $messages = $value is Traversable<_>
                ? Vec\map($value, $message ==> (string)($message as arraykey))
                : vec[(string)($value as arraykey)];
            $expected[] = tuple($key, $messages);
        }
        return $expected;
    }

    private static function encodeErrors(mixed $errors): string {
        return \json_encode(
            $errors,
            \JSON_PRETTY_PRINT |
                \JSON_UNESCAPED_SLASHES |
                \JSON_UNESCAPED_UNICODE,
        ) as string;
    }

    private function jsonErrors(
        string $responseKey,
    ): KeyedContainer<arraykey, mixed> {
        $errors = Arr::get($this->json(), $responseKey);
        return $errors is KeyedContainer<_, _> ? $errors : dict[];
    }

    public function assertJsonValidationErrors(
        ErrorKeys $errors,
        string $responseKey = 'errors',
    ): this {
        $expected = self::errorExpectations($errors);
        PHPUnit::withResponse($this)
            ->assertNotEmpty($expected, 'No validation errors were provided.');
        $jsonErrors = $this->jsonErrors($responseKey);
        $errorMessage = !C\is_empty($jsonErrors)
            ? "Response has the following JSON validation errors:\n\n".
            self::encodeErrors($jsonErrors).
            "\n"
            : 'Response does not have JSON validation errors.';
        foreach ($expected as list($key, $messages)) {
            $this->assertJsonValidationErrorFor($key, $responseKey);
            foreach ($messages as $expectedMessage) {
                $actual = $jsonErrors[$key] ?? null;
                $found = false;
                foreach (
                    $actual is Traversable<_> ? $actual : vec[$actual] as
                        $jsonErrorMessage
                ) {
                    if (
                        Str\contains(
                            (string)($jsonErrorMessage as ?arraykey),
                            $expectedMessage,
                        )
                    ) {
                        $found = true;
                        break;
                    }
                }
                if (!$found)
                    PHPUnit::withResponse($this)->fail(
                        'Failed to find a validation error in the response for key and message: \''.
                        $key.
                        '\' => \''.
                        $expectedMessage.
                        "'\n\n".
                        $errorMessage,
                    );
            }
        }
        return $this;
    }

    public function assertOnlyJsonValidationErrors(
        ErrorKeys $errors,
        string $responseKey = 'errors',
    ): this {
        $this->assertJsonValidationErrors($errors, $responseKey);
        $expectedKeys = keyset(Vec\map(
            self::errorExpectations($errors),
            $expected ==> $expected[0],
        ));
        $unexpected = Vec\filter(
            Vec\keys($this->jsonErrors($responseKey)),
            $key ==> !C\contains_key($expectedKeys, (string)$key),
        );
        PHPUnit::withResponse($this)->assertTrue(
            C\is_empty($unexpected),
            'Response has unexpected validation errors: '.
            Str\join(Vec\map($unexpected, $key ==> "'".(string)$key."'"), ', '),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertJsonValidationErrorFor(
        string $key,
        string $responseKey = 'errors',
    ): this {
        $jsonErrors = $this->jsonErrors($responseKey);
        $errorMessage = !C\is_empty($jsonErrors)
            ? "Response has the following JSON validation errors:\n\n".
            self::encodeErrors($jsonErrors).
            "\n"
            : 'Response does not have JSON validation errors.';
        PHPUnit::withResponse($this)->assertArrayHasKey(
            $key,
            $jsonErrors,
            'Failed to find a validation error in the response for key: \''.
            $key.
            "'\n\n".
            $errorMessage,
        );
        return $this;
    }

    public function assertJsonMissingValidationErrors(
        ?ErrorKeys $keys = null,
        string $responseKey = 'errors',
    ): this {
        if ($this->getContent() === '') {
            PHPUnit::withResponse($this)->assertTrue(true);
            return $this;
        }
        $json = $this->json();
        if (!Arr::has($json, $responseKey)) {
            PHPUnit::withResponse($this)->assertTrue(true);
            return $this;
        }
        $errors = $this->jsonErrors($responseKey);
        if ($keys is null && C\count($errors) > 0)
            PHPUnit::withResponse($this)->fail(
                "Response has unexpected validation errors: \n\n".
                self::encodeErrors($errors),
            );
        foreach (self::errorExpectations($keys) as list($key, $_)) {
            PHPUnit::withResponse($this)->assertFalse(
                ($errors[$key] ?? null) is nonnull,
                'Found unexpected validation error for key: \''.$key.'\'',
            );
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function assertJsonIsArray(?string $key = null): this {
        $data = $this->json($key);
        $encoded = (string)\json_encode($data);
        PHPUnit::withResponse($this)->assertTrue(
            $data is Container<_> &&
                Str\starts_with($encoded, '[') &&
                Str\ends_with($encoded, ']'),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function assertJsonIsObject(?string $key = null): this {
        $data = $this->json($key);
        $encoded = (string)\json_encode($data);
        PHPUnit::withResponse($this)->assertTrue(
            $data is Container<_> &&
                Str\starts_with($encoded, '{') &&
                Str\ends_with($encoded, '}'),
        );
        return $this;
    }

    public function decodeResponseJson(): AssertableJsonString {
        $decoded = $this->decodedResponseJson;
        if ($decoded is nonnull) return $decoded;
        $testJson = new AssertableJsonString(
            $this->baseResponse->getCallback() is nonnull
                ? $this->streamedContent()
                : $this->getContent(),
        );
        $decodedResponse = $testJson->json();
        if ($decodedResponse is null || $decodedResponse === false) {
            $exception = $this->baseResponse->exception;
            if ($exception is nonnull) throw $exception;
            PHPUnit::withResponse($this)
                ->fail('Invalid JSON was returned from the route.');
        }
        $this->decodedResponseJson = $testJson;
        return $testJson;
    }

    public function json(?string $key = null): mixed {
        return $this->decodeResponseJson()->json($key);
    }

    public function collect(?string $key = null): Collection<arraykey, mixed> {
        $value = $this->json($key);
        return new Collection(
            $value is KeyedContainer<_, _>
                ? $value
                : ($value is null ? dict[] : vec[$value]),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertViewIs(string $value): this {
        $view = $this->ensureResponseHasView();
        PHPUnit::withResponse($this)->assertEquals($value, $view->name());
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertViewHas(
        ExpectedKeys $key,
        ExpectedValue $value = null,
    ): this {
        if ($key is KeyedContainer<_, _>) return $this->assertViewHasAll($key);
        $data = $this->gatheredViewData($this->ensureResponseHasView());
        $actual = Arr::get($data, $key);
        if ($value is null) {
            PHPUnit::withResponse($this)->assertTrue(
                Arr::has($data, $key),
                'Failed asserting that the data contains the key ['.$key.'].',
            );
        } else if (self::isCallback($value)) {
            PHPUnit::withResponse($this)->assertTrue(
                self::call($value, $actual),
                'Failed asserting that the value at ['.
                $key.
                '] fulfills the expectations defined by the closure.',
            );
        } else {
            PHPUnit::withResponse($this)->assertEquals(
                $value,
                $actual,
                'Failed asserting that ['.$key.'] matches the expected value.',
            );
        }
        return $this;
    }

    // Whether an expectation is a callback rather than a value.
    private static function isCallback(ExpectedValue $value): bool {
        return !(
            $value is null ||
            $value is bool ||
            $value is int ||
            $value is float ||
            $value is string ||
            $value is KeyedContainer<_, _>
        );
    }

    private static function call(ExpectedValue $callback, mixed $actual): bool {
        if (
            $callback is null ||
            $callback is bool ||
            $callback is int ||
            $callback is float ||
            $callback is string ||
            $callback is KeyedContainer<_, _>
        )
            return false;
        return $callback($actual);
    }

    public function assertViewHasAll(
        KeyedContainer<arraykey, ExpectedValue> $bindings,
    ): this {
        foreach ($bindings as $key => $value) {
            if ($key is int) {
                $this->assertViewHas((string)($value as arraykey));
            } else {
                $this->assertViewHas($key, $value);
            }
        }
        return $this;
    }

    public function viewData(?string $key = null): mixed {
        $data = $this->gatheredViewData($this->ensureResponseHasView());
        if ($key is null) return $data;
        return $data[$key];
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertViewMissing(string $key): this {
        $data = $this->gatheredViewData($this->ensureResponseHasView());
        PHPUnit::withResponse($this)->assertFalse(Arr::has($data, $key));
        return $this;
    }

    // The view's data over the factory's shared data, as gatherData()
    // merges them (without rendering Renderable values).
    private function gatheredViewData(View $view): dict<string, mixed> {
        if (!($view is \Illuminate\View\View)) return $view->getData();
        $data = $view->getFactory()->getShared();
        foreach ($view->getData() as $key => $value)
            $data[$key] = $value;
        return $data;
    }

    protected function ensureResponseHasView(): View {
        $original = $this->baseResponse->original;
        if (!($original is View))
            PHPUnit::withResponse($this)->fail('The response is not a view.');
        return $original;
    }

    protected function responseHasView(): bool {
        return $this->baseResponse->original is View;
    }

    private function isJsonResponse(): bool {
        return $this->header('Content-Type') === 'application/json';
    }

    // The session's errors in the bag, by key.
    private function sessionErrors(
        string $errorBag,
    ): dict<arraykey, vec<string>> {
        $errors = $this->session()->get('errors');
        return $errors is ViewErrorBag
            ? $errors->getBag($errorBag)->getMessages()
            : dict[];
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertValid(
        ?ErrorKeys $keys = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $errorBag = 'default',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $responseKey = 'errors',
    ): this {
        if ($this->isJsonResponse())
            return
                $this->assertJsonMissingValidationErrors($keys, $responseKey);
        $errors = $this->sessionErrors($errorBag);
        if (C\is_empty($errors)) {
            PHPUnit::withResponse($this)->assertTrue(true);
            return $this;
        }
        if ($keys is null)
            PHPUnit::withResponse($this)->fail(
                "Response has unexpected validation errors: \n\n".
                self::encodeErrors($errors),
            );
        foreach (self::errorExpectations($keys) as list($key, $_)) {
            PHPUnit::withResponse($this)->assertFalse(
                C\contains_key($errors, $key),
                'Found unexpected validation error for key: \''.$key.'\'',
            );
        }
        return $this;
    }

    public function assertInvalid(
        ?ErrorKeys $errors = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $errorBag = 'default',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $responseKey = 'errors',
    ): this {
        if ($this->isJsonResponse())
            return $this->assertJsonValidationErrors(
                $errors ?? vec[],
                $responseKey,
            );
        $this->assertSessionHas('errors');
        $sessionErrors = $this->sessionErrors($errorBag);
        $errorMessage = !C\is_empty($sessionErrors)
            ? "Response has the following validation errors in the session:\n\n".
            self::encodeErrors($sessionErrors).
            "\n"
            : 'Response does not have validation errors in the session.';
        foreach (self::errorExpectations($errors) as list($key, $messages)) {
            PHPUnit::withResponse($this)->assertArrayHasKey(
                $key,
                $sessionErrors,
                'Failed to find a validation error in session for key: \''.
                $key.
                "'\n\n".
                $errorMessage,
            );
            foreach ($messages as $message) {
                $hasError = C\any(
                    $sessionErrors[$key] ?? vec[],
                    $sessionErrorMessage ==>
                        Str\contains($sessionErrorMessage, $message),
                );
                if (!$hasError)
                    PHPUnit::withResponse($this)->fail(
                        'Failed to find a validation error for key and message: \''.
                        $key.
                        '\' => \''.
                        $message.
                        "'\n\n".
                        $errorMessage,
                    );
            }
        }
        return $this;
    }

    public function assertOnlyInvalid(
        ?ErrorKeys $errors = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $errorBag = 'default',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $responseKey = 'errors',
    ): this {
        if ($this->isJsonResponse())
            return $this->assertOnlyJsonValidationErrors(
                $errors ?? vec[],
                $responseKey,
            );
        $this->assertSessionHas('errors');
        $expectedKeys = keyset(Vec\map(
            self::errorExpectations($errors),
            $expected ==> $expected[0],
        ));
        $unexpected = Vec\filter(
            Vec\keys($this->sessionErrors($errorBag)),
            $key ==> !C\contains_key($expectedKeys, (string)$key),
        );
        PHPUnit::withResponse($this)->assertTrue(
            C\is_empty($unexpected),
            'Response has unexpected validation errors: '.
            Str\join(Vec\map($unexpected, $key ==> "'".(string)$key."'"), ', '),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertSessionHas(
        ExpectedKeys $key,
        ExpectedValue $value = null,
    ): this {
        if ($key is KeyedContainer<_, _>)
            return $this->assertSessionHasAll($key);
        if ($value is null) {
            PHPUnit::withResponse($this)->assertTrue(
                $this->session()->has($key),
                'Session is missing expected key ['.$key.'].',
            );
        } else if (self::isCallback($value)) {
            PHPUnit::withResponse($this)
                ->assertTrue(self::call($value, $this->session()->get($key)));
        } else {
            PHPUnit::withResponse($this)
                ->assertEquals($value, $this->session()->get($key));
        }
        return $this;
    }

    public function assertSessionHasAll(
        KeyedContainer<arraykey, ExpectedValue> $bindings,
    ): this {
        $actual = dict[];
        $expected = dict[];
        foreach ($bindings as $key => $value) {
            if ($key is int) {
                $this->assertSessionHas((string)($value as arraykey));
                continue;
            }
            if ($value is nonnull && self::isCallback($value)) {
                $this->assertSessionHas($key, $value);
            } else {
                $expected[$key] = $value;
                $actual[$key] = $this->session()->get($key);
            }
        }
        if (!C\is_empty($expected))
            PHPUnit::withResponse($this)->assertEquals($expected, $actual);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertSessionHasInput(
        ExpectedKeys $key,
        ExpectedValue $value = null,
    ): this {
        if ($key is KeyedContainer<_, _>) {
            foreach ($key as $k => $v) {
                if ($k is int)
                    $this->assertSessionHasInput((string)($v as arraykey));
                else $this->assertSessionHasInput($k, $v);
            }
            return $this;
        }
        if ($value is null) {
            PHPUnit::withResponse($this)->assertTrue(
                $this->session()->hasOldInput($key),
                'Session is missing expected key ['.$key.'].',
            );
        } else if (self::isCallback($value)) {
            PHPUnit::withResponse($this)->assertTrue(
                self::call($value, $this->session()->getOldInput($key)),
            );
        } else {
            PHPUnit::withResponse($this)
                ->assertEquals($value, $this->session()->getOldInput($key));
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertSessionMissingInput(SeeValues $key): this {
        foreach ($key is string ? vec[$key] : $key as $k) {
            PHPUnit::withResponse($this)->assertFalse(
                $this->session()->hasOldInput($k),
                'Session has unexpected key ['.$k.'].',
            );
        }
        return $this;
    }

    public function assertSessionHasErrors(
        ErrorKeys $keys = vec[],
        ?string $format = null,
        string $errorBag = 'default',
    ): this {
        $this->assertSessionHas('errors');
        $errors = $this->session()->get('errors') as ViewErrorBag
            |> $$->getBag($errorBag);
        foreach (self::rawErrorKeys($keys) as $key => $value) {
            if ($key is int) {
                $name = (string)($value as arraykey);
                PHPUnit::withResponse($this)->assertTrue(
                    $errors->has($name),
                    'Session missing error: '.$name,
                );
            } else {
                PHPUnit::withResponse($this)->assertContains(
                    $value is bool ? ($value ? '1' : '') : $value,
                    self::messages($errors->get($key, $format)),
                );
            }
        }
        return $this;
    }

    // A message bag key's messages, flattened when the key was a wildcard.
    private static function messages(
        \Illuminate\Contracts\Support\MessageBagMessages $messages,
    ): vec<string> {
        return $messages is vec<_> ? $messages : Vec\flatten(vec($messages));
    }

    private static function rawErrorKeys(
        ?ErrorKeys $keys,
    ): KeyedContainer<arraykey, mixed> {
        if ($keys is null) return vec[];
        return $keys is string ? vec[$keys] : $keys;
    }

    public function assertSessionDoesntHaveErrors(
        ErrorKeys $keys = vec[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $format = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $errorBag = 'default',
    ): this {
        $keys = self::rawErrorKeys($keys);
        if (C\is_empty($keys)) return $this->assertSessionHasNoErrors();
        $bag = $this->session()->get('errors');
        if ($bag is null) {
            PHPUnit::withResponse($this)->assertTrue(true);
            return $this;
        }
        $errors = ($bag as ViewErrorBag)->getBag($errorBag);
        foreach ($keys as $key => $value) {
            if ($key is int) {
                $name = (string)($value as arraykey);
                PHPUnit::withResponse($this)->assertFalse(
                    $errors->has($name),
                    'Session has unexpected error: '.$name,
                );
            } else {
                PHPUnit::withResponse($this)
                    ->assertNotContains(
                        $value,
                        self::messages($errors->get($key, $format)),
                    );
            }
        }
        return $this;
    }

    public function assertSessionHasNoErrors(): this {
        $hasErrors = $this->session()->has('errors');
        $errors = dict[];
        $sessionErrors = $this->session()->get('errors');
        if ($hasErrors && $sessionErrors is ViewErrorBag) {
            foreach ($sessionErrors->getBags() as $bag => $messages)
                $errors[$bag] = $messages->all();
        }
        PHPUnit::withResponse($this)->assertFalse(
            $hasErrors,
            "Session has unexpected errors: \n\n".self::encodeErrors($errors),
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertSessionHasErrorsIn(
        string $errorBag,
        ErrorKeys $keys = vec[],
        ?string $format = null,
    ): this {
        return $this->assertSessionHasErrors($keys, $format, $errorBag);
    }

    public function assertSessionMissing(
        ExpectedKeys $key,
        ExpectedValue $value = null,
    ): this {
        if ($key is KeyedContainer<_, _>) {
            foreach ($key as $item)
                $this->assertSessionMissing((string)($item as arraykey));
            return $this;
        }
        if ($value is null) {
            PHPUnit::withResponse($this)->assertFalse(
                $this->session()->has($key),
                'Session has unexpected key ['.$key.'].',
            );
        } else if (self::isCallback($value)) {
            PHPUnit::withResponse($this)
                ->assertFalse(self::call($value, $this->session()->get($key)));
        } else {
            PHPUnit::withResponse($this)
                ->assertNotEquals($value, $this->session()->get($key));
        }
        return $this;
    }

    // The session the request used, or the redirect's.
    protected function session(): Store {
        $session = $this->baseRequest?->session;
        if ($session is null) {
            $response = $this->baseResponse;
            if ($response is RedirectResponse)
                $session = $response->getSession();
        }
        if ($session is null)
            PHPUnit::withResponse($this)->fail('The request has no session.');
        return $session;
    }

    // Laravel's Dumpable::dd(): dump the content (or the given JSON key)
    // and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(?string $key = null): noreturn {
        $this->dump($key);
        exit(1);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(?string $key = null): this {
        $content = $this->getContent();
        $error = null;
        $json = \json_decode_with_error(
            $content,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        $value = $error is null ? $json : $content;
        \var_dump($key is null ? $value : Arr::get($value, $key));
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function dumpHeaders(): this {
        \var_dump($this->baseResponse->headers);
        return $this;
    }

    // Dump the headers from the response and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ddHeaders(): noreturn {
        $this->dumpHeaders();
        exit(1);
    }

    // Dump the body of the response, decoded when it is JSON, and end the
    // script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ddBody(?string $key = null): noreturn {
        $content = $this->content();
        $error = null;
        \json_decode_with_error($content, inout $error);
        if ($error is null) $this->ddJson($key);
        \var_dump($content);
        exit(1);
    }

    // Dump the JSON payload from the response and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ddJson(?string $key = null): noreturn {
        \var_dump($this->json($key));
        exit(1);
    }

    // Dump the session from the response and end the script.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ddSession(vec<string> $keys = vec[]): noreturn {
        $this->dumpSession($keys);
        exit(1);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function dumpSession(vec<string> $keys = vec[]): this {
        \var_dump(
            C\is_empty($keys)
                ? $this->session()->all()
                : $this->session()->only($keys),
        );
        return $this;
    }

    // The streamed response's chunks, joined.
    public function streamedContent(): string {
        $content = $this->streamedContent;
        if ($content is nonnull) return $content;
        $callback = $this->baseResponse->getCallback();
        if ($callback is null)
            PHPUnit::withResponse($this)
                ->fail('The response is not a streamed response.');
        $content = '';
        foreach ($callback() as $chunk)
            $content .= $chunk;
        $this->streamedContent = $content;
        return $content;
    }

    public function withExceptions(
        LoggedExceptionCollection $exceptions,
    ): this {
        $this->exceptions = $exceptions;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(arraykey $offset): bool {
        if ($this->responseHasView()) {
            $data = $this->viewData() as dict<_, _>;
            return ($data[$offset] ?? null) is nonnull;
        }
        $json = $this->json();
        return $json is KeyedContainer<_, _> &&
            ($json[$offset] ?? null) is nonnull;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetGet(arraykey $offset): mixed {
        if ($this->responseHasView()) return $this->viewData((string)$offset);
        return ($this->json() as KeyedContainer<_, _>)[$offset];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetSet(arraykey $offset, mixed $value): noreturn {
        throw new \LogicException(
            'Response data may not be mutated using array access.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(arraykey $offset): noreturn {
        throw new \LogicException(
            'Response data may not be mutated using array access.',
        );
    }

    private static function urls(): UrlGenerator {
        return ServiceContainer::getInstance()->get<UrlGenerator>();
    }

    private static function application(): Application {
        return ServiceContainer::getInstance()->get<Application>();
    }
}
