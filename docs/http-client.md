# HTTP client

`PendingRequest` wraps an `HttpClient` with a base URL, reusable headers or bearer token, query encoding, JSON, form and multipart requests. Configuration mutates the pending request. Configure `retry(attempts, delayMs)` to retry HTTP errors and transport failures, including for POST and PATCH. Buffered requests return an `Illuminate\Http\Client\Response` with `status()`, `body()`, `headers()`, and JSON access. `RequestException::$response` carries the same response object. Use `Hacklar\HttpResponses::toShape()` when passing a buffered response to code that accepts a transport response shape.

`Illuminate\Http\Client\Factory` creates a fresh pending request for each verb and accepts typed global options for the base URL, headers, and total timeout. Pass an absolute HTTP URL to an unbound factory. With `baseUrl()` configured, a relative path is joined to the base URL and an absolute HTTP URL is sent as given, as in Laravel. The example application registers the factory as a shared service.

```hack
$http = new \Illuminate\Http\Client\Factory();
$http->preventStrayRequests()->fake(dict[
    'https://api.example.test/posts' =>
        \Illuminate\Http\Client\Factory::response(dict['saved' => true], 201),
]);
$response = await $http->post('https://api.example.test/posts', dict['title' => 'Release notes']);
$http->assertSent(($request, $reply) ==> $request->method() === 'POST' && $reply?->status() === 201);
```

Use `fakeSequence()` to script retries and transport failures. `recorded()` exposes outgoing requests and their responses, including a null response for a connection failure. For a passed-through stream, recording captures status and headers and leaves the body available to the caller.

## Concurrent requests

`pool()` sends named and indexed requests concurrently. Pass a positive limit to cap in-flight requests. Results include responses and per-request exceptions. Use `as()` to name an entry and `using()` to configure its pending request. For example, a pool can request a summary and an audit log at the same time.

```hack
$responses = await $http->pool($pool ==> {
    $pool->as('summary')->get('https://api.example.test/summary');
    $pool->as('audit')->using($request ==> {
        $request->withHeaders(dict['X-Detail' => 'full']);
    })->get('https://api.example.test/audit');
}, 2);
```

`batch()` builds a group for a later `await $batch->send()`. Use `before()`, `progress()`, `catch()`, `then()`, and `finally()` to observe its lifecycle. Batch results keep definition order. To run one at the end of a request, pass its deferred callback collection to `$batch->defer($request->deferred)`.

## Middleware

Register outgoing middleware on a factory with `globalMiddleware()` or on one pending request with `withMiddleware()`. The callback receives the outgoing request and an asynchronous continuation. Use the request and response mapping methods for a single transformation, such as `$http->globalRequestMiddleware($request ==> $request->withHeader('X-Client', 'Hacklar'))`. Request mappings run before fake matching and recording. Response mappings can update headers while a live HSL body stays available to the caller.

## Request bodies

Use `asJson()` or `asForm()` with `post()`, `put()`, `patch()`, `delete()`, and `query()`. Use `acceptJson()` to request a JSON response and `contentType()` to set an explicit request content type. `withBody()` supplies buffered bytes for one send and reuses those bytes on each retry.

Use `asMultipart()` for multipart form fields, or call `attach($name, $contents, $filename, $headers)` to add a file and select multipart encoding. The next request combines its form fields with the queued attachments and sets the request's `Content-Type` to match the generated boundary. An attachment can be a byte string or a caller-owned HSL read handle. Hacklar reads the remaining bytes once within the request's total timeout and buffers the encoded body for retries. `open()` also accepts queued attachments and streams the response.

## Responses and cookies

Use `$response->cookies()` to inspect a snapshot of the exchange's cookie jar with `toArray()` or `getCookieByName()`. Call `withCookies($cookies, $domain)` to seed the jar and reuse it for requests and retries on the same pending client. Use an empty dict to start a fresh jar. The client applies domain, path, HTTPS, and expiry rules when sending cookies, and accepts cookie updates from both buffered and streaming response headers.

`collect()` returns decoded JSON as a native `dict<arraykey, mixed>`. It preserves object keys and list indexes, wraps a scalar at index `0`, and returns an empty dict for null or missing values. It accepts the same dotted path and decoding flags as `json()`.

Use `fluent()` for an `Illuminate\Support\Fluent` projection with dotted `get()` and `set()` methods, `has()` for presence, and `scope()` for an independent nested projection. `value()` reads a literal key. Edits affect the projection and leave the buffered response available for further reads.

## Streaming, retries and timeouts

Use `PendingRequest::open` or `CurlClient::open` to receive the status and headers before consuming the caller-owned HSL response body. Close the body when finished. Use `ServerEvents::read($body)->next()` to consume complete server-sent events, including multiline data and the last event ID. Use `CurlClient::stream` for callback-based consumption. A truncated transfer raises a transport exception.

Configure outbound attempts and delays with `retry($attempts, $delayMs, $when)`. A vector of delays specifies one retry per entry. The optional callback can select eligible failures and change the pending request's headers for the next attempt. Use `totalTimeout()` to cap the whole operation. Streaming retries happen before the response body handle is returned.

Set `totalTimeout($milliseconds)` to share one deadline across retries and backoff. With cURL this covers buffered responses through body completion and streamed responses through the final headers. After handoff, the stream uses its read timeouts. Pass zero to clear the total timeout. Custom adapters can enforce the deadline during I/O by implementing `DeadlineHttpClient`. The client checks other adapters between attempts and when they return.

[Back to the documentation index](README.md)
