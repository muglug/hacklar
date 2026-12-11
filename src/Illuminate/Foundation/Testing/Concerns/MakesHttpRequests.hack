namespace Illuminate\Foundation\Testing\Concerns;

use namespace HH\Lib\{C, Dict, Str};
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Http\{Request, Response, UploadedFile};
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Testing\{LoggedExceptionCollection, TestResponse};

// Laravel's Uri|string request URI.
case type RequestUri = string | \Illuminate\Support\Uri;

/**
 * Laravel's HTTP testing helpers: requests go through the application's
 * HTTP kernel and come back as TestResponse. Hack differences:
 * - The request methods are async and must be awaited.
 * - Cookies are sent unencrypted unless withEncryptedCookies() is called,
 *   as this port's EncryptCookies middleware is optional; Laravel encrypts
 *   them unless disableCookieEncryption() is called.
 * - withoutMiddleware() skips every middleware; Laravel can also skip only
 *   the given classes, but middleware here are closures with no class to
 *   name, so passing middleware is not supported.
 * - The last request is kept, so the session and authentication helpers
 *   can read the state it ended with.
 * - Headers and cookies are strings; json() encodes $data with json_encode
 *   options as Laravel does.
 */
trait MakesHttpRequests {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    protected dict<string, string> $defaultHeaders = dict[];
    protected dict<string, string> $defaultCookies = dict[];
    protected dict<string, string> $unencryptedCookies = dict[];
    protected dict<string, mixed> $serverVariables = dict[];
    protected bool $followRedirects = false;
    protected bool $encryptCookies = false;
    protected bool $withCredentials = false;
    protected ?Request $latestRequest = null;

    // Provided by InteractsWithSession and InteractsWithAuthentication.
    abstract public function withSession(dict<string, mixed> $data): this;
    abstract protected function applySessionToRequest(
        Request $request,
    ): Awaitable<void>;
    abstract protected function applyAuthenticationToRequest(
        Request $request,
    ): Awaitable<void>;

    // Define additional headers to be sent with the request.
    public function withHeaders(dict<string, string> $headers): this {
        $this->defaultHeaders = Dict\merge($this->defaultHeaders, $headers);
        return $this;
    }

    // Add a header to be sent with the request.
    public function withHeader(string $name, string $value): this {
        $this->defaultHeaders[$name] = $value;
        return $this;
    }

    // Remove a header from the request.
    public function withoutHeader(string $name): this {
        unset($this->defaultHeaders[$name]);
        return $this;
    }

    // Remove headers from the request.
    public function withoutHeaders(vec<string> $headers): this {
        foreach ($headers as $name)
            $this->withoutHeader($name);
        return $this;
    }

    // Add an authorization token for the request.
    public function withToken(string $token, string $type = 'Bearer'): this {
        return $this->withHeader('Authorization', $type.' '.$token);
    }

    // Add a basic authentication header to the request.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withBasicAuth(string $username, string $password): this {
        return
            $this->withToken(\base64_encode($username.':'.$password), 'Basic');
    }

    // Remove the authorization token from the request.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withoutToken(): this {
        return $this->withoutHeader('Authorization');
    }

    // Flush all the configured headers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flushHeaders(): this {
        $this->defaultHeaders = dict[];
        return $this;
    }

    // Define a set of server variables to be sent with the requests.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withServerVariables(dict<string, mixed> $server): this {
        $this->serverVariables = $server;
        return $this;
    }

    // Disable middleware for the test: all of it, or only the given
    // entries. Middleware are typed entries rather than container-built
    // classes, so the given closures, terminable middleware (matched by
    // class) and alias references are dropped from the global and route
    // middleware in place of Laravel's pass-through bindings.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withoutMiddleware(
        ?\Illuminate\Routing\RouteMiddlewareList $middleware = null,
    ): this {
        $app = $this->app();
        if ($middleware is null) {
            $app->instance<\HackCompat\Foundation\MiddlewareDisabled>(
                new \HackCompat\Foundation\MiddlewareDisabled(),
            );
            return $this;
        }
        $disabled = $app->bound<\HackCompat\Foundation\DisabledMiddleware>()
            ? $app->get<\HackCompat\Foundation\DisabledMiddleware>()
            : new \HackCompat\Foundation\DisabledMiddleware(vec[]);
        $app->instance<\HackCompat\Foundation\DisabledMiddleware>(
            $disabled->with(
                $middleware is vec<_> ? $middleware : vec[$middleware],
            ),
        );
        return $this;
    }

    // Enable middleware for the test: all of it, or the given entries.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withMiddleware(
        ?\Illuminate\Routing\RouteMiddlewareList $middleware = null,
    ): this {
        $app = $this->app();
        if ($middleware is null) {
            $app->forgetInstance<\HackCompat\Foundation\MiddlewareDisabled>();
            return $this;
        }
        if ($app->bound<\HackCompat\Foundation\DisabledMiddleware>())
            $app->instance<\HackCompat\Foundation\DisabledMiddleware>(
                $app->get<\HackCompat\Foundation\DisabledMiddleware>()
                    ->without(
                        $middleware is vec<_> ? $middleware : vec[$middleware],
                    ),
            );
        return $this;
    }

    // Define additional cookies to be sent with the request.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withCookies(dict<string, string> $cookies): this {
        $this->defaultCookies = Dict\merge($this->defaultCookies, $cookies);
        return $this;
    }

    // Add a cookie to be sent with the request.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withCookie(string $name, string $value): this {
        $this->defaultCookies[$name] = $value;
        return $this;
    }

    // Define additional cookies that will not be encrypted.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withUnencryptedCookies(
        dict<string, string> $cookies,
    ): this {
        $this->unencryptedCookies =
            Dict\merge($this->unencryptedCookies, $cookies);
        return $this;
    }

    // Add a cookie that will not be encrypted.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withUnencryptedCookie(string $name, string $value): this {
        $this->unencryptedCookies[$name] = $value;
        return $this;
    }

    // Automatically follow any redirects returned from the response.
    public function followingRedirects(): this {
        $this->followRedirects = true;
        return $this;
    }

    // Include cookies and authorization headers for JSON requests.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withCredentials(): this {
        $this->withCredentials = true;
        return $this;
    }

    // Disable automatic encryption of cookie values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function disableCookieEncryption(): this {
        $this->encryptCookies = false;
        return $this;
    }

    // Encrypt the cookies sent with withCookie(s), as EncryptCookies
    // expects. Laravel does this by default.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withEncryptedCookies(): this {
        $this->encryptCookies = true;
        return $this;
    }

    // Set the referer header and previous URL session value.
    public function from(string $url): this {
        $this->withSession(dict['_previous.url' => $url]);
        return $this->withHeader('referer', $url);
    }

    // Set the referer header and previous URL session value from a route.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function fromRoute(
        string $name,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $parameters = dict[],
    ): this {
        return $this->from($this->app()->route($name, $parameters));
    }

    // Set the Precognition header to "true".
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withPrecognition(): this {
        return $this->withHeader('Precognition', 'true');
    }

    // Visit the given URI with a GET request.
    public function get(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'GET',
            $uri,
            dict[],
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a GET request, expecting a JSON response.
    public function getJson(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('GET', $uri, dict[], $headers, $options);
    }

    // Visit the given URI with a POST request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function post(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'POST',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a POST request, expecting a JSON response.
    public function postJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('POST', $uri, $data, $headers, $options);
    }

    // Visit the given URI with a PUT request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function put(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'PUT',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a PUT request, expecting a JSON response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function putJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('PUT', $uri, $data, $headers, $options);
    }

    // Visit the given URI with a PATCH request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function patch(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'PATCH',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a PATCH request, expecting a JSON response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function patchJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('PATCH', $uri, $data, $headers, $options);
    }

    // Visit the given URI with a DELETE request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function delete(
        RequestUri $uri,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<arraykey, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'DELETE',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a DELETE request, expecting a JSON response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function deleteJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('DELETE', $uri, $data, $headers, $options);
    }

    // Visit the given URI with an OPTIONS request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function options(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'OPTIONS',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with an OPTIONS request, expecting JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function optionsJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('OPTIONS', $uri, $data, $headers, $options);
    }

    // Visit the given URI with a HEAD request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function head(
        RequestUri $uri,
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'HEAD',
            $uri,
            dict[],
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a QUERY request.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function query(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
    ): Awaitable<TestResponse> {
        return $this->call(
            'QUERY',
            $uri,
            $data,
            $this->prepareCookiesForRequest(),
            dict[],
            $this->transformHeadersToServerVars($headers),
        );
    }

    // Visit the given URI with a QUERY request, expecting a JSON response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function queryJson(
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        return $this->json('QUERY', $uri, $data, $headers, $options);
    }

    // Call the given URI with a JSON request.
    public function json(
        string $method,
        RequestUri $uri,
        dict<arraykey, mixed> $data = dict[],
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): Awaitable<TestResponse> {
        $files = $this->extractFilesFromDataArray(inout $data);
        $content = \json_encode($data, $options);
        $content = $content is string ? $content : '';
        $headers = Dict\merge(
            dict[
                'CONTENT_LENGTH' => (string)Str\length($content),
                'CONTENT_TYPE' => 'application/json',
                'Accept' => 'application/json',
            ],
            $headers,
        );
        return $this->call(
            $method,
            $uri,
            dict[],
            $this->prepareCookiesForJsonRequest(),
            $files,
            $this->transformHeadersToServerVars($headers),
            $content,
        );
    }

    // Call the given URI and return the response.
    public async function call(
        string $method,
        RequestUri $uri,
        dict<arraykey, mixed> $parameters = dict[],
        dict<string, string> $cookies = dict[],
        dict<arraykey, mixed> $files = dict[],
        dict<string, mixed> $server = dict[],
        ?string $content = null,
    ): Awaitable<TestResponse> {
        $kernel = $this->app()->get<HttpKernel>();
        $files = Dict\merge(
            $files,
            $this->extractFilesFromDataArray(inout $parameters),
        );
        $request = Request::create(
            $this->prepareUrlForRequest($uri),
            $method,
            $parameters,
            $cookies,
            $files,
            Dict\merge($this->serverVariables, $server),
            $content,
        );
        await $this->prepareRequestState($request);
        $this->latestRequest = $request;
        $response = await $kernel->handle($request);
        await $kernel->terminate($request, $response);
        if ($this->followRedirects) {
            $this->followRedirects = false;
            return await $this->followRedirects($response, $request);
        }
        return $this->createTestResponse($response, $request);
    }

    // The request the last call() sent, if any.
    public function latestRequest(): ?Request {
        return $this->latestRequest;
    }

    // Apply the pending session data and authenticated user to a request.
    private async function prepareRequestState(
        Request $request,
    ): Awaitable<void> {
        await $this->applySessionToRequest($request);
        await $this->applyAuthenticationToRequest($request);
    }

    // Turn the given URI into a fully qualified URL.
    protected function prepareUrlForRequest(RequestUri $uri): string {
        $uri = $uri is string ? $uri : $uri->__toString();
        if (
            Str\starts_with($uri, 'http://') ||
            Str\starts_with($uri, 'https://')
        )
            return $uri;
        $uri = Str\strip_prefix($uri, '/');
        $url = $this->app()->bound<UrlGenerator>()
            ? $this->app()->get<UrlGenerator>()->to($uri)
            : 'http://localhost/'.$uri;
        return Str\trim($url, '/');
    }

    // Transform headers array to array of $_SERVER vars with HTTP_* format.
    protected function transformHeadersToServerVars(
        dict<string, string> $headers,
    ): dict<string, mixed> {
        $server = dict[];
        foreach (
            Dict\merge($this->defaultHeaders, $headers) as $name => $value
        ) {
            $name = Str\replace(Str\uppercase($name), '-', '_');
            $server[$this->formatServerHeaderKey($name)] = $value;
        }
        return $server;
    }

    // Format the header name for the server array.
    protected function formatServerHeaderKey(string $name): string {
        if (
            !Str\starts_with($name, 'HTTP_') &&
            $name !== 'CONTENT_TYPE' &&
            $name !== 'CONTENT_LENGTH' &&
            $name !== 'REMOTE_ADDR'
        )
            return 'HTTP_'.$name;
        return $name;
    }

    // Extract the file uploads from the given data array.
    protected function extractFilesFromDataArray(
        inout dict<arraykey, mixed> $data,
    ): dict<arraykey, mixed> {
        $files = dict[];
        foreach ($data as $key => $value) {
            if ($value is UploadedFile) {
                $files[$key] = $value;
                unset($data[$key]);
            } else if ($value is dict<_, _>) {
                $nested = dict($value);
                $found = $this->extractFilesFromDataArray(inout $nested);
                if (!C\is_empty($found)) $files[$key] = $found;
                $data[$key] = $nested;
            }
        }
        return $files;
    }

    // If enabled, encrypt cookie values for request.
    protected function prepareCookiesForRequest(): dict<string, string> {
        if (!$this->encryptCookies)
            return Dict\merge($this->defaultCookies, $this->unencryptedCookies);
        $encrypter = $this->app()->get<Encrypter>();
        return Dict\merge(
            Dict\map_with_key(
                $this->defaultCookies,
                ($key, $value) ==> $encrypter->encrypt(
                    CookieValuePrefix::create($key, $encrypter->getKey()).
                    $value,
                    false,
                ),
            ),
            $this->unencryptedCookies,
        );
    }

    // If enabled, add cookies for JSON requests.
    protected function prepareCookiesForJsonRequest(): dict<string, string> {
        return
            $this->withCredentials ? $this->prepareCookiesForRequest() : dict[];
    }

    // Follow a redirect chain until a non-redirect is received.
    protected async function followRedirects(
        Response $response,
        Request $request,
    ): Awaitable<TestResponse> {
        $test = $this->createTestResponse($response, $request);
        while ($test->isRedirect()) {
            $test = await $this->get($test->header('Location') ?? '/');
        }
        return $test;
    }

    // Create the test response instance from the given response.
    protected function createTestResponse(
        Response $response,
        ?Request $request,
    ): TestResponse {
        return TestResponse::fromBaseResponse($response, $request)
            ->withExceptions(
                $this->app()->bound<LoggedExceptionCollection>()
                    ? $this->app()->get<LoggedExceptionCollection>()
                    : new LoggedExceptionCollection(),
            );
    }

    // Reset the headers, cookies and server variables between tests.
    protected function flushHttpState(): void {
        $this->defaultHeaders = dict[];
        $this->defaultCookies = dict[];
        $this->unencryptedCookies = dict[];
        $this->serverVariables = dict[];
        $this->followRedirects = false;
        $this->withCredentials = false;
        $this->latestRequest = null;
    }
}
