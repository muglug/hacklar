namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function network_client_test(): Awaitable<void> {
    $args = \HH\global_get('argv') as vec<_>;
    $url = ($args[1] ?? null) as string;
    $client = new Hacklar\CurlClient();
    if (($args[2] ?? '') === '--multipart') {
        await test_socket_multipart($client, $url);
        return;
    }
    if (($args[2] ?? '') === '--cookies') {
        await test_socket_cookies($client, $url);
        return;
    }
    if (($args[2] ?? '') === '--abandon') {
        $pending = $client->request('GET', $url.'/await/pending', dict[], null);
        await \HH\Asio\usleep(20000);
        invariant(
            !\HH\Asio\has_finished($pending),
            'The request ends with a native cURL wait still pending',
        );
        return;
    }
    $blocked = $client->request('GET', $url.'/await/blocked', dict[], null);
    $released =
        await $client->request('GET', $url.'/await/release', dict[], null);
    $completed = await $blocked;
    invariant(
        $released['status'] === 204 && $completed['body'] === 'released',
        'Native cURL waits allow another request to unblock an active transfer',
    );
    await test_retry_policy($client, $url);
    await test_retry_deadline($client, $url);
    $reply = await $client->request(
        'POST',
        $url.'/echo',
        dict['X-Test' => 'framework'],
        'loopback body',
    );
    invariant(
        $reply['status'] === 201 &&
            $reply['body'] === 'framework:loopback body' &&
            (($reply['headers'] ?? dict[])['server'] ?? vec[]) !== vec[],
        'HTTP request headers, body and status',
    );
    $trace = new \Laravel\Tracing\Trace('', 1.0);
    $parent = new \Laravel\Tracing\Span($trace, null, 'request', 1);
    $traced = new \Laravel\Tracing\TracedHttpClient($client, $parent);
    $posted = await (new \Illuminate\Http\Client\PendingRequest($traced, $url))
        ->withHeaders(dict['X-Test' => 'posted'])
        ->open('POST', '/echo', 'stream response');
    $postedBody = $posted['body'];
    using ($postedBody->closeWhenDisposed()) {
        $contents = await $postedBody->readAllAsync();
        invariant(
            $posted['status'] === 201 &&
                \HH\Lib\Str\starts_with(
                    $posted['headers']['x-request-trace'][0] ?? '',
                    '00-'.$trace->id.'-',
                ) &&
                ($trace->spans[0]['parentSpanId'] ?? null) === $parent->id &&
                $contents === 'posted:stream response',
            'Stream open sends request bodies and propagates trace context',
        );
    }
    try {
        $postedBody->readImpl();
        invariant_violation('Read from closed response accepted');
    } catch (\HH\Lib\OS\ErrnoException $error) {
        invariant(
            $error->getErrno() === \HH\Lib\OS\Errno::EBADF,
            'Closed stream uses the HSL file descriptor error',
        );
    }
    $events = new \HH\Lib\Ref<vec<Hacklar\ServerEvent>>(vec[]);
    $sse = new Hacklar\ServerEvents(
        $event ==> {
            $events->value[] = $event;
        },
        1024,
    );
    $sse->feed("id: test\r");
    $sse->feed("\nevent: chunk\n");
    $stream = await $client->stream(
        'GET',
        $url.'/events',
        dict[],
        null,
        ($status, $chunk) ==> {
            invariant($status === 200, 'Stream status');
            $sse->feed($chunk);
        },
    );
    invariant(
        $stream['body'] === '' &&
            $events->value ===
                vec[shape(
                    'event' => 'chunk',
                    'id' => 'test',
                    'data' => "one\ntwo",
                )],
        'Incremental SSE response',
    );
    $pending = (new \Illuminate\Http\Client\PendingRequest($client, $url))
        ->withToken('client-key')
        ->ensureSuccessful();
    $reply = await $pending->open('GET', '/stream');
    invariant(
        $reply['status'] === 200 &&
            ($reply['headers']['x-request-authorization'][0] ?? '') ===
                'Bearer client-key',
        'Open returns status and headers before the peer sends the end',
    );
    $body = $reply['body'];
    using ($body->closeWhenDisposed()) {
        $seen = vec[];
        $stream = Hacklar\ServerEvents::read($body);
        while (true) {
            $event = await $stream->next();
            if ($event is null) break;
            $seen[] = $event['data'];
            if ($event['data'] === 'early') {
                $released = await $client->request(
                    'GET',
                    $url.'/release',
                    dict[],
                    null,
                );
                invariant(
                    $released['status'] === 204,
                    'Peer sent the end only after consuming the first event',
                );
            }
        }
        invariant(
            $seen === vec['early', 'late'],
            'Async SSE is yielded before transfer finishes',
        );
    }
    try {
        await $pending->open('GET', '/missing');
        invariant_violation('Unsuccessful stream status accepted');
    } catch (\Illuminate\Http\Client\RequestException $error) {
        invariant(
            $error->response->status() === 404,
            'Stream status error captures headers',
        );
    }
    try {
        await $pending->get('/missing');
        invariant_violation('Unsuccessful status accepted');
    } catch (\Illuminate\Http\Client\RequestException $error) {
        invariant(
            $error->response->body() === 'missing' &&
                $error->response->reason() === 'Not Found' &&
                $error->response->effectiveUri() === $url.'/missing' &&
                ($error->response->handlerStats()['http_code'] ?? null) ===
                    404 &&
                $error->getMessage() ===
                    "HTTP request returned status code 404:\nmissing\n",
            'Buffered status errors retain the wire metadata and summarize the response body',
        );
    }
    $reply = await $pending->open('GET', '/truncated');
    $body = $reply['body'];
    using ($body->closeWhenDisposed()) {
        try {
            await $body->readAllAsync();
            invariant_violation('Incomplete stream accepted');
        } catch (\Illuminate\Http\Client\ConnectionException $error) {
            invariant(!$error->timedOut(), 'Truncation differs from a timeout');
        }
    }
    $idle = await $pending->open('GET', '/idle');
    $body = $idle['body'];
    using ($body->closeWhenDisposed()) {
        try {
            await $body->readAllowPartialSuccessAsync(1, 50000000);
            invariant_violation('Idle read ignored deadline');
        } catch (\Illuminate\Http\Client\ConnectionException $error) {
            invariant($error->timedOut(), 'Idle stream has a typed timeout');
        }
    }
    $firstAttempt = new \HH\Lib\IO\MemoryHandle('retry');
    $calls = new \HH\Lib\Ref(0);
    $fake = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 200, 'body' => 'ordinary'),
        $_ ==> {
            $calls->value++;
            return $calls->value === 1
                ? shape(
                    'status' => 503,
                    'headers' => dict[],
                    'body' => $firstAttempt,
                )
                : shape(
                    'status' => 200,
                    'headers' => dict[],
                    'body' => new \HH\Lib\IO\MemoryHandle('streamed'),
                );
        },
    );
    $opened = await (new \Illuminate\Http\Client\PendingRequest($fake, $url))
        ->retry(2, 0)
        ->open('GET', '/fixture');
    try {
        await $firstAttempt->readAllAsync();
        invariant_violation('Discarded stream remained open');
    } catch (\HH\Lib\OS\ErrnoException $error) {
        invariant(
            $error->getErrno() === \HH\Lib\OS\Errno::EBADF,
            'Discarded stream closed before retry',
        );
    }
    $body = $opened['body'];
    using ($body->closeWhenDisposed()) {
        invariant(
            await $body->readAllAsync() === 'streamed',
            'Fake streaming response',
        );
    }
    invariant(
        \HH\Lib\C\count($fake->sent()) === 2 &&
            $fake->sent()[0]['url'] === $url.'/fixture',
        'Streaming fake records the request',
    );
    try {
        await $client->request('GET', $url.'/truncated', dict[], null);
        invariant_violation('Incomplete response accepted');
    } catch (\Illuminate\Http\Client\HttpClientException $e) {
        invariant(
            \HH\Lib\Str\starts_with($e->getMessage(), 'HTTP transfer failed'),
            'Transport error',
        );
    }
}

async function test_socket_multipart(
    Hacklar\CurlClient $client,
    string $url,
): Awaitable<void> {
    $multipart = await (
        new \Illuminate\Http\Client\PendingRequest($client, $url)
    )
        ->attach('file', "\0\xff", 'sample.bin', dict[
            'Content-Type' => 'application/octet-stream',
        ])
        ->post('/multipart', dict['label' => 'a b']);
    invariant(
        $multipart->status() === 201 &&
            $multipart->json() ===
                vec[
                    dict[
                        'name' => 'label',
                        'filename' => null,
                        'type' => 'text/plain',
                        'hex' => '612062',
                    ],
                    dict[
                        'name' => 'file',
                        'filename' => 'sample.bin',
                        'type' => 'application/octet-stream',
                        'hex' => '00ff',
                    ],
                ],
        'A real MIME parser receives the scalar field and exact attachment',
    );
}

async function test_socket_cookies(
    Hacklar\CurlClient $client,
    string $url,
): Awaitable<void> {
    $request = (new \Illuminate\Http\Client\PendingRequest($client, $url))
        ->withCookies(dict['seed' => '1'], '127.0.0.1');
    $issued = await $request->get('/cookies/scope/set');
    $inside = await $request->get('/cookies/scope/show');
    $outside = await $request->get('/cookies/show');
    $scoped = $issued->cookies()->getCookieByName('scoped');
    invariant(
        $issued->body() === 'seed=1' &&
            $scoped is nonnull &&
            $scoped['value'] === 'one' &&
            $scoped['http_only'] &&
            $scoped['path'] === '/cookies/scope' &&
            $inside->body() === 'scoped=one; seed=1; plain=two' &&
            $outside->body() === 'seed=1; plain=two',
        'Real HTTP responds with separate cookie lines and replays them by path',
    );
}

async function test_retry_deadline(
    Hacklar\CurlClient $client,
    string $url,
): Awaitable<void> {
    $pending = (
        new \Illuminate\Http\Client\PendingRequest($client, $url)
    )->retry(4, 0);
    await expect_deadline(
        $pending->totalTimeout(150)->get('/deadline/body'),
        650,
    );
    await expect_deadline(
        (new \Illuminate\Http\Client\PendingRequest($client, $url))
            ->timeout(0.15)
            ->get('/deadline/body'),
        650,
    );
    $trace = new \Laravel\Tracing\Trace('', 1.0);
    $traced = new \Laravel\Tracing\TracedHttpClient(
        $client,
        new \Laravel\Tracing\Span($trace, null, 'request', 1),
    );
    await expect_deadline(
        (new \Illuminate\Http\Client\PendingRequest($traced, $url))->retry(2, 0)
            ->totalTimeout(150)
            ->open('GET', '/deadline/headers'),
        650,
    );
    invariant(
        \HH\Lib\C\count($trace->spans) === 1,
        'Trace includes timed-out attempt',
    );

    $start = \clock_gettime_ns(\CLOCK_MONOTONIC);
    $stopped = await $pending->retry(3, 800, null, false)
        ->totalTimeout(150)
        ->get('/deadline/backoff');
    invariant(
        $stopped->status() === 503 &&
            \clock_gettime_ns(\CLOCK_MONOTONIC) - $start < 600000000,
        'A wait outside the budget returns the latest response immediately',
    );
    await expect_deadline(
        $pending->retry(4, 130)->totalTimeout(430)->get('/deadline/cumulative'),
        650,
    );

    $slowRetry = new \Illuminate\Http\Client\PendingRequest(
        new Hacklar\CurlClient(null, 1),
        $url,
    );
    $reply = await $slowRetry->retry(2, 0)
        ->totalTimeout(3500)
        ->get('/deadline/retry-after');
    invariant(
        $reply->status() === 200,
        'Retry delay is independent of the response Retry-After header',
    );
    $reply = await $slowRetry->retry(2, 0)
        ->totalTimeout(3000)
        ->get('/deadline/short-attempt');
    invariant(
        $reply->status() === 200,
        'A shorter attempt timeout can leave enough budget for another attempt',
    );
    $reset = await $pending->totalTimeout(1)
        ->totalTimeout(0)
        ->get('/deadline/reset');
    invariant(
        $reset->status() === 200,
        'A zero total timeout clears the deadline',
    );
    $reply =
        await $pending->totalTimeout(180)->open('GET', '/deadline/handoff');
    $body = $reply['body'];
    using ($body->closeWhenDisposed()) {
        invariant(
            await $body->readAllAsync() === 'done',
            'A caller-owned stream can outlive the retry deadline',
        );
    }

    $metadata = new Hacklar\AwsCredentialChain(
        $client,
        $client,
        new \Illuminate\Process\Factory(),
        new Hacklar\Clock(),
        ($name, $default) ==> $name === 'AWS_CONTAINER_CREDENTIALS_FULL_URI'
            ? $url.'/deadline/credentials'
            : $default,
    );
    $signed = new Hacklar\CurlClient(shape(
        'origin' => $url,
        'region' => 'us-east-1',
        'service' => 's3',
        'credentials' => $metadata,
    ));
    await expect_deadline(
        (new \Illuminate\Http\Client\PendingRequest($signed, $url))
            ->totalTimeout(160)
            ->get('/deadline/signed'),
        650,
    );
}

async function expect_deadline<T>(
    Awaitable<T> $attempt,
    int $limitMs,
): Awaitable<void> {
    $start = \clock_gettime_ns(\CLOCK_MONOTONIC);
    try {
        await $attempt;
        invariant_violation('Expected an HTTP transport deadline');
    } catch (\Illuminate\Http\Client\ConnectionException $error) {
        invariant($error->timedOut(), 'HTTP deadline has a typed timeout');
    }
    invariant(
        \clock_gettime_ns(\CLOCK_MONOTONIC) - $start < $limitMs * 1000000,
        'HTTP transfer finished within its deadline allowance',
    );
}

async function test_retry_policy(
    Hacklar\CurlClient $client,
    string $url,
): Awaitable<void> {
    $pending = (
        new \Illuminate\Http\Client\PendingRequest($client, $url)
    )->retry(4, 0);
    $scheduled = await $pending->retry(vec[20, 60, 60])->get('/retry/schedule');
    $seconds = await $pending->get('/retry/seconds');
    invariant(
        $scheduled->status() === 200 && $seconds->status() === 200,
        'Retry schedule covers server and rate-limit errors',
    );

    $opened = await $pending->open('GET', '/retry/date');
    $body = $opened['body'];
    using ($body->closeWhenDisposed()) {
        $contents = await $body->readAllAsync();
        invariant(
            $opened['status'] === 200 && $contents === 'retried',
            'A streamed 503 follows the explicit retry schedule',
        );
    }
    $long = await $pending->get('/retry/long');
    $conflict = await $pending->get('/retry/default-conflict');
    invariant(
        $long->status() === 200 && $conflict->status() === 200,
        'Explicit retries cover every HTTP error without automatic Retry-After delays',
    );
    $limited = new \Illuminate\Http\Client\PendingRequest(
        new Hacklar\CurlClient(null, 1),
        $url,
    );
    $shortLimit = await $limited->retry(2, 0)->get('/retry/short-limit');
    invariant(
        $shortLimit->status() === 200,
        'Retry-After does not override the configured retry schedule',
    );

    $custom = $pending->retry(
        4,
        0,
        ($error, $_request, $method) ==> $method === 'POST' &&
            $error is \Illuminate\Http\Client\RequestException &&
            $error->response->status() === 409,
    );
    $unkeyed = await $custom->send('POST', '/retry/unkeyed', 'purchase');
    $keyed = await $custom
        ->withHeaders(dict['Idempotency-Key' => 'test-request'])
        ->send('POST', '/retry/keyed', 'purchase');
    invariant(
        $unkeyed->status() === 200 &&
            $keyed->status() === 200 &&
            $keyed->body() === 'purchase',
        'Explicit retries replay POST requests with or without an idempotency key',
    );

    $transport = await $pending
        ->retry(
            4,
            0,
            ($error, $_request, $_method) ==> $error
                is \Illuminate\Http\Client\ConnectionException,
        )
        ->get('/retry/transport');
    invariant($transport->status() === 200, 'Retry typed connection failure');

    $exposed = await $pending->open('GET', '/retry/truncated');
    $body = $exposed['body'];
    using ($body->closeWhenDisposed()) {
        try {
            await $body->readAllAsync();
            invariant_violation('Incomplete stream accepted');
        } catch (\Illuminate\Http\Client\ConnectionException $error) {
            invariant(
                !$error->timedOut(),
                'Reading a stream exposes truncation',
            );
        }
    }
}
