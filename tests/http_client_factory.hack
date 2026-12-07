namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use type HH\Lib\Ref;
use type Illuminate\Http\Client\{
    ConnectionException,
    Factory,
    Request,
    Response,
    StrayRequestException,
};
use type Hacklar\Testing\FakeHttpClient;

<<__EntryPoint>>
async function http_client_factory_tests(): Awaitable<void> {
    $transport = new FakeHttpClient(
        $request ==> shape(
            'status' => 200,
            'body' => $request['method'].':'.$request['url'],
        ),
    );
    $http = new Factory($transport);
    $http->record()
        ->preventStrayRequests()
        ->allowStrayRequests(vec['https://wire.test/*'])
        ->assertNothingSent();
    try {
        await $http->get('https://blocked.test/api');
        invariant_violation('Expected to reject a stray request');
    } catch (StrayRequestException $error) {
        invariant(
            Str\contains($error->getMessage(), 'https://blocked.test/api'),
            'The exception identifies the unmatched URL',
        );
    }
    $http->assertNothingSent();
    foreach (
        vec[
            '//wire.test/api',
            'file:///etc/passwd',
            'https://who@wire.test/api',
        ] as $url
    ) {
        try {
            await $http->get($url);
            invariant_violation('Expected to reject an invalid URL');
        } catch (\HH\InvariantException $error) {
            invariant(
                $error->getMessage() === 'Expected an absolute HTTP URL',
                'Invalid absolute URL rejected before dispatch',
            );
        }
    }
    $configured = new Ref(0);
    $http->globalOptions(() ==> {
        $configured->value++;
        return shape(
            'base_uri' => 'https://wire.test/v1',
            'headers' => dict['X-Client' => 'default'],
            'timeout_ms' => 1000,
        );
    });
    $first = await $http->withHeaders(dict['x-client' => 'override'])
        ->get('/status', dict['note' => 'two words']);
    $second = await $http->head('/ready', dict['wait' => '1']);
    $third = await $http->get('/health', dict['probe' => 'yes']);
    invariant(
        $first->body() === 'GET:https://wire.test/v1/status?note=two%20words' &&
            $second->body() === 'HEAD:https://wire.test/v1/ready?wait=1' &&
            $third->body() === 'GET:https://wire.test/v1/health?probe=yes' &&
            $configured->value === 3 &&
            ($transport->sent()[0]['headers']['x-client'] ?? null) ===
                'override' &&
            ($transport->sent()[1]['headers']['x-client'] ?? null) ===
                'default',
        'Defaults resolve on each fresh pending request and overrides stay local',
    );
    $http->assertSent(
        ($request, $_reply) ==> $request->method() === 'GET' &&
            $request->data() === dict['note' => 'two words'],
    );
    try {
        await $http->baseUrl('https://wire.test')
            ->get('https://blocked.test/api');
        invariant_violation('Expected bound requests to reject absolute paths');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Expected a local HTTP resource path',
            'A bound request preserves its origin',
        );
    }

    $http->globalOptions(shape())
        ->fake(dict[
            'https://api.test/posts*' => Factory::response(
                dict['saved' => true],
                201,
                dict['X-Version' => vec['1', '2']],
            ),
            'https://api.test/form' => 202,
            'https://api.test/upload' => 'received',
            'https://api.test/echo' => async (Request $request) ==>
                Factory::response($request->body()),
        ]);
    $post = await $http->post(
        'https://api.test/posts',
        dict['title' => 'Release notes'],
    );
    $form = await $http->createPendingRequest()
        ->asForm()
        ->post('https://api.test/form', dict['name' => 'Ada']);
    $upload = await $http->createPendingRequest()
        ->attach('file', 'contents', 'notes.txt')
        ->post('https://api.test/upload');
    $echo = await $http->send('PUT', 'https://api.test/echo', 'message');
    $put =
        await $http->put('https://api.test/posts/1', dict['title' => 'Edited']);
    $patch = await $http->patch(
        'https://api.test/posts/1',
        dict['title' => 'Updated'],
    );
    $delete =
        await $http->delete('https://api.test/posts/1', dict['force' => true]);
    invariant(
        $post->status() === 201 &&
            $post->json('saved') === true &&
            $post->header('x-version') === '1, 2' &&
            $form->status() === 202 &&
            $upload->body() === 'received' &&
            $echo->body() === 'message' &&
            $put->status() === 201 &&
            $patch->status() === 201 &&
            $delete->status() === 201,
        'HTTP response fakes support typed bodies, status codes, headers, and callbacks',
    );
    $http->assertSent(
        ($request, $response) ==> $request->method() === 'POST' &&
            $request->isJson() &&
            $request->hasHeader('Content-Type') &&
            $request->hasHeaders(
                dict['CONTENT-TYPE' => vec['application/json']],
            ) &&
            ($request->headers()['content-type'] ?? null) ===
                vec['application/json'] &&
            $request->data() === dict['title' => 'Release notes'] &&
            $response?->status() === 201,
    );
    $http->assertSent(
        ($request, $_response) ==>
            $request->isForm() && $request->data() === dict['name' => 'Ada'],
    );
    $http->assertSent(
        ($request, $_response) ==> $request->isMultipart() &&
            Str\contains($request->body(), 'notes.txt') &&
            $request->hasFile('file') &&
            $request->hasFile('file', 'contents', 'notes.txt') &&
            !$request->hasFile('file', 'other') &&
            !$request->hasFile('missing'),
    );
    $http->assertSent(
        ($request, $_response) ==> $request->isJson() &&
            $request->offsetExists('title') &&
            !$request->offsetExists('missing') &&
            $request->offsetGet('title') === 'Release notes' &&
            !$request->hasFile('title'),
    );
    $sample = new Request('POST', 'https://api.test/x', dict[], null);
    $refused = 0;
    try {
        $sample->offsetSet('a', 1);
    } catch (\LogicException $_) {
        $refused++;
    }
    try {
        $sample->offsetUnset('a');
    } catch (\LogicException $_) {
        $refused++;
    }
    invariant(
        $refused === 2 &&
            $sample->withData(vec['first'])->offsetGet(0) === 'first' &&
            $sample->offsetExists(0) &&
            !$sample->offsetExists('0') &&
            $sample->setRequestAttributes(dict['retry' => 2])->attributes() ===
                dict['retry' => 2],
        'Client requests expose their data through array access',
    );
    $http->assertNotSent(
        ($request, $_response) ==> $request->method() === 'GET',
    );
    $http->assertSentCount(7);
    invariant(
        C\count($transport->sent()) === 3,
        'Fakes never call the configured transport',
    );

    $retry = new Factory($transport);
    $retry->fakeSequence('https://api.test/retry')
        ->pushFailedConnection('connection lost')
        ->pushStatus(503, dict['Retry-After' => '0'])
        ->push('ready', 200, dict['X-Ready' => 'yes'])
        ->whenEmpty(Factory::response('fallback', 204));
    $reply = await $retry->createPendingRequest()
        ->retry(3)
        ->get('https://api.test/retry');
    $retry->assertSequencesAreEmpty();
    $retry->assertSentInOrder(vec[
        (Request $request, ?Response $response) ==>
            $request->method() === 'GET' && $response is null,
        (Request $_request, ?Response $response) ==>
            $response?->status() === 503,
        'https://api.test/retry',
    ]);
    invariant(
        $reply->body() === 'ready' && $reply->header('x-ready') === 'yes',
        'Retry consumes fake responses one at a time',
    );
    $fallback = await $retry->get('https://api.test/retry');
    invariant(
        $fallback->status() === 204,
        'An exhausted sequence uses its fallback',
    );
    $file = \sys_get_temp_dir().'/hacklar-sequence-'.\bin2hex(\random_bytes(4));
    \file_put_contents($file, '{"from":"file"}');
    $files = new Factory($transport);
    $files->fakeSequence('https://api.test/file')
        ->pushFile($file, 201, dict['X-File' => 'yes'])
        ->whenEmpty(Factory::response('', 404));
    $fromFile = await $files->get('https://api.test/file');
    \unlink($file);
    invariant(
        $fromFile->status() === 201 &&
            $fromFile->body() === '{"from":"file"}' &&
            $fromFile->header('x-file') === 'yes',
        'A sequence can answer with a file',
    );
    $mutation = '';
    try {
        $fromFile->offsetSet('from', 'elsewhere');
    } catch (\LogicException $error) {
        $mutation = $error->getMessage();
    }
    try {
        $fromFile->offsetUnset('from');
    } catch (\LogicException $_) {
        $mutation .= '!';
    }
    invariant(
        $fromFile->offsetExists('from') &&
            !$fromFile->offsetExists('missing') &&
            $fromFile->offsetGet('from') === 'file' &&
            $mutation ===
                'Response data may not be mutated using array access.!',
        'Responses read their JSON with array access and refuse writes',
    );
    invariant(
        \Illuminate\Routing\Exceptions\MissingRateLimiterException::forLimiterAndUser(
            'uploads',
            'App\\User',
        )->getMessage() ===
            'Rate limiter [App\\User::uploads] is not defined.',
        'Missing per-user limiters name the model',
    );

    $exhaust = new Factory($transport);
    $sequence = $exhaust->sequence(vec[Factory::failedConnection()]);
    $exhaust->stubUrl('api.test/failure', $sequence);
    try {
        await $exhaust->get('https://api.test/failure');
        invariant_violation('Expected a fake transport failure');
    } catch (ConnectionException $error) {
        invariant(
            $error->getMessage() === 'HTTP fake connection failed.',
            'Default fake failure propagates',
        );
    }
    try {
        await $exhaust->get('https://api.test/failure');
        invariant_violation('Expected sequence exhaustion');
    } catch (\OutOfBoundsException $_error) {
        $exhaust->assertSequencesAreEmpty();
    }
    invariant(
        $sequence->dontFailWhenEmpty()->isEmpty(),
        'A fallback leaves the queue empty',
    );
    $empty = await $exhaust->get('https://api.test/failure');
    invariant(
        $empty->status() === 200,
        'An exhausted sequence can return an empty success',
    );

    $streams = new Factory($transport);
    $streams->stubUrl('api.test/stream', Factory::response('fake stream'))
        ->allowStrayRequests();
    $stream = await $streams->createPendingRequest()
        ->open('GET', 'https://api.test/stream');
    $live = await $streams->createPendingRequest()
        ->open('GET', 'https://wire.test/stream');
    try {
        $fakeBody = await $stream['body']->readAllAsync();
        $liveBody = await $live['body']->readAllAsync();
        invariant(
            $fakeBody === 'fake stream' &&
                $liveBody === 'GET:https://wire.test/stream',
            'Faked and passed-through streams retain readable bodies',
        );
        $streams->assertSentInOrder(
            vec['https://api.test/stream', 'https://wire.test/stream'],
        );
        invariant(
            $streams->recorded()[1][1]?->body() === '',
            'Recording leaves live streams undrained',
        );
    } finally {
        $stream['body']->close();
        $live['body']->close();
    }
    $all = (new Factory())->fake();
    invariant(
        (await $all->get('https://any.test'))->status() === 200,
        'Default fake handles any HTTP URL',
    );
    $late = new Factory($transport);
    $pending = $late->createPendingRequest();
    $late->record()->assertNothingSent();
    await $pending->get('https://wire.test/late');
    $late->assertSentInOrder(vec['https://wire.test/late']);

    $metadata = new Factory($transport);
    $metadata->stubUrl('https://api.test/metadata', new Response(shape(
        'status' => 202,
        'body' => '',
        'reason' => 'Background work accepted',
        'protocol_version' => '2',
        'handler_stats' => dict['url' => 'https://api.test/effective'],
    )));
    $reply = await $metadata->get('https://api.test/metadata');
    invariant(
        $reply->reason() === 'Background work accepted' &&
            $reply->getProtocolVersion() === '2' &&
            $reply->effectiveUri() === 'https://api.test/effective',
        'A fake preserves the supplied response metadata',
    );
    $metadata->assertSent(
        ($_request, $recorded) ==> $recorded?->reason() === $reply->reason() &&
            $recorded?->getProtocolVersion() === $reply->getProtocolVersion() &&
            $recorded?->effectiveUri() === $reply->effectiveUri(),
    );
    await pending_request_options();
}

async function pending_request_options(): Awaitable<void> {
    $transport = new FakeHttpClient(
        $request ==> shape(
            'status' => Str\contains($request['url'], 'fail') ? 500 : 200,
            'body' => (string)\json_encode(dict[
                'url' => $request['url'],
                'authorization' => $request['headers']['authorization'] ?? null,
                'agent' => $request['headers']['user-agent'] ?? null,
                'trace' => $request['headers']['x-trace'] ?? null,
            ]),
        ),
    );
    $http = new Factory($transport);
    $reply = await $http->createPendingRequest()
        ->withHeader('X-Trace', 'one')
        ->replaceHeaders(dict['x-trace' => 'two'])
        ->withBasicAuth('ada', 'secret')
        ->withUserAgent(' agent/1 ')
        ->withQueryParameters(dict['key' => 'k'])
        ->withUrlParameters(dict[
            'endpoint' => 'https://api.test/v1',
            'page' => 'a b/c',
        ])
        ->get('{+endpoint}/{page}', dict['q' => 'x']);
    invariant(
        $reply->json() ===
            dict[
                'url' => 'https://api.test/v1/a%20b%2Fc?q=x&key=k',
                'authorization' => 'Basic '.\base64_encode('ada:secret'),
                'agent' => 'agent/1',
                'trace' => 'two',
            ],
        'Pending requests apply headers, auth, query and URL parameters',
    );
    $hooks = new Ref(vec[]);
    $client = $http->createPendingRequest();
    $hooked = await $client
        ->beforeSending(($request, $pending) ==> {
            $hooks->value[] = $request->url();
            return $pending === $client
                ? $request->withHeader('X-Trace', 'hook')
                : null;
        })
        ->beforeSending(($_request, $_pending) ==> null)
        ->afterResponse($response ==> {
            $hooks->value[] = (string)$response->status();
            return null;
        })
        ->afterResponse(
            $response ==> $response->status() === 200
                ? Factory::response('replaced')
                : null,
        )
        ->get('https://api.test/hooks');
    invariant(
        $hooks->value === vec['https://api.test/hooks', '200'] &&
            $hooked->body() === 'replaced',
        'Request and response hooks run and may replace their values',
    );
    $plain = await $http->createPendingRequest()
        ->withUserAgent('drop')
        ->withUserAgent(null)
        ->throwIf(false)
        ->get('https://api.test/fail');
    invariant(
        $plain->status() === 500 &&
            (($plain->json() as dict<_, _>)['agent'] ?? null) is null,
        'throwIf(false) leaves failures as responses',
    );
    $seen = new Ref(vec[]);
    foreach (vec[true, false] as $unless) {
        try {
            $pending = $http->createPendingRequest();
            $pending = $unless
                ? $pending->throwUnless(false)
                : $pending->throw(($response, $exception) ==> {
                    $seen->value[] = tuple(
                        $response->status(),
                        $exception->response === $response,
                    );
                });
            await $pending->get('https://api.test/fail');
            invariant_violation('Expected a request exception');
        } catch (\Illuminate\Http\Client\RequestException $error) {
            $seen->value[] = $error->response->status();
        }
    }
    invariant(
        $seen->value === vec[500, tuple(500, true), 500],
        'throw calls its callback before throwing',
    );
}
