namespace Hacklar\Test;

use namespace HH\Lib\{C, IO, Ref, Str, Vec};
use namespace Illuminate\Http\Client;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Support\Fluent;

<<__EntryPoint>>
async function http_client_parity_tests(): Awaitable<void> {
    $counts = new \HH\Lib\Ref<dict<string, int>>(dict[]);
    $wire = new \Hacklar\Testing\FakeHttpClient($request ==> {
        $url = $request['url'];
        $count = ($counts->value[$url] ?? 0) + 1;
        $counts->value[$url] = $count;
        if (Str\ends_with($url, '/transport'))
            throw new Client\ConnectionException('Disconnected');
        $status = Str\ends_with($url, '/redirect')
            ? 302
            : (Str\ends_with($url, '/always') || $count < 3 ? 422 : 200);
        return shape(
            'status' => $status,
            'body' => 'attempt '.(string)$count,
            'headers' => dict['X-Attempt' => vec[(string)$count]],
        );
    });
    $pending = new Client\PendingRequest($wire, 'https://parity.test');
    $alias = $pending;
    $configured = $pending->withHeaders(dict['X-Parity' => 'set'])->retry(3);
    $post = await $alias->send('POST', '/post', 'purchase');
    invariant(
        \spl_object_hash($configured) === \spl_object_hash($pending) &&
            $post->status() === 200 &&
            ($wire->sent()[2]['headers']['x-parity'] ?? null) === 'set' &&
            !C\contains_key($wire->sent()[0]['headers'], 'idempotency-key'),
        'Configuration mutates the shared pending request and explicit retries cover POST',
    );
    try {
        await $pending->get('/always');
        invariant_violation('Exhausted retries must throw by default');
    } catch (Client\RequestException $error) {
        invariant(
            $error->response->unprocessableEntity() &&
                $error->response->body() === 'attempt 3' &&
                $error->response->header('x-attempt') === '3' &&
                $error->getCode() === 422 &&
                ($counts->value['https://parity.test/always'] ?? 0) === 3,
            'Exhaustion carries the last response',
        );
    }
    $pending->retry(2, 0, null, false);
    $failure = await $pending->get('/always');
    invariant(
        $failure->status() === 422 &&
            ($counts->value['https://parity.test/always'] ?? 0) === 5,
        'Disabling throw returns the final failed response',
    );
    $calls = new \HH\Lib\Ref(0);
    $pending->retry(3, 0, ($error, $request, $method) ==> {
        invariant(
            $error is Client\RequestException && $method === 'PATCH',
            'Retry callback gets the error and actual method',
        );
        $request->withHeaders(dict['X-Retry' => 'changed']);
        $calls->value++;
        return true;
    });
    $callback = await $pending->send('PATCH', '/callback');
    $sent = $wire->sent();
    invariant(
        $callback->status() === 200 &&
            $calls->value === 2 &&
            ($sent[C\count($sent) - 1]['headers']['x-retry'] ?? null) ===
                'changed',
        'Callbacks can modify subsequent attempts',
    );
    $delays = new \HH\Lib\Ref<vec<int>>(vec[]);
    $pending->retry(3, ($attempt, $_error) ==> {
        $delays->value[] = $attempt;
        return 0;
    });
    await $pending->get('/delays');
    invariant(
        $delays->value === vec[1, 2],
        'Retry delay callbacks receive the failed attempt number',
    );
    $pending->retry(vec[0, 0]);
    $sequence = await $pending->get('/sequence');
    invariant(
        $sequence->status() === 200 &&
            ($counts->value['https://parity.test/sequence'] ?? 0) === 3,
        'Delay arrays specify one additional attempt per entry',
    );
    $pending->retry(3, 0, ($_error, $_request, $_method) ==> false, false);
    $stopped = await $pending->get('/stopped');
    invariant(
        $stopped->status() === 422 &&
            ($counts->value['https://parity.test/stopped'] ?? 0) === 1,
        'The predicate can stop retries and return the response',
    );
    $pending->retry(3);
    $redirect = await $pending->get('/redirect');
    invariant(
        $redirect->status() === 302 &&
            ($counts->value['https://parity.test/redirect'] ?? 0) === 1,
        'Redirects are not HTTP errors',
    );
    $pending->retry(2, 0, null, false);
    try {
        await $pending->get('/transport');
        invariant_violation('Connection failures always throw');
    } catch (Client\ConnectionException $_) {
        invariant(
            ($counts->value['https://parity.test/transport'] ?? 0) === 2,
            'Disabling response exceptions does not suppress transport failures',
        );
    }
    fluent_data_projections();
    await http_client_response_contract();
    await http_client_fluent_requests();
    await http_client_multipart_requests();
    await http_client_cookies();
    verify_fluent_response();
    fluent_date_data();
    fluent_string_data();
    echo "HTTP client Laravel parity passed\n";
}

async function http_client_cookies(): Awaitable<void> {
    $attempts = new \HH\Lib\Ref(0);
    $wire = new \Hacklar\Testing\FakeHttpClient($request ==> {
        $url = $request['url'];
        $status = 200;
        $headers = dict[];
        if (Str\ends_with($url, '/private/set')) {
            $headers = dict[
                'Set-Cookie' => vec[
                    'sid=global; Path=/',
                    'sid=private; Secure; HttpOnly; SameSite=Lax; Max-Age=3600',
                    'peer=valid; Domain=.example.test; Path=/',
                ],
                'set-cookie' => vec[
                    'outsider=ignored; Domain=outside.test',
                    'expired=ignored; Expires=Wed, 09 Jun 2021 10:18:14 GMT',
                    "invalid=ignored\r\nInjected: true",
                ],
            ];
        } else if (Str\ends_with($url, '/private/remove')) {
            $headers['set-cookie'] = vec[
                'sid=gone; Path=/private; Max-Age=0; Expires=Thu, 31 Dec 2099 20:00:00 GMT',
            ];
        } else if (Str\ends_with($url, '/retry')) {
            $attempts->value++;
            if ($attempts->value === 1) {
                $status = 503;
                $headers['set-cookie'] = vec['retry=next; Path=/'];
            }
        } else if (Str\ends_with($url, '/stream')) {
            $headers['set-cookie'] = vec['streamed=yes; Path=/'];
        }
        return shape(
            'status' => $status,
            'body' => $request['headers']['cookie'] ?? '',
            'headers' => $headers,
        );
    });
    $base = 'https://api.example.test';
    $unseeded = new Client\PendingRequest($wire, $base);
    $snapshot = await $unseeded->get('/private/set');
    $cookies = $snapshot->cookies()->toArray();
    invariant(
        Vec\map($cookies, $cookie ==> $cookie['value']) ===
            vec['global', 'private', 'valid'] &&
            $cookies[1]['path'] === '/private' &&
            $cookies[1]['host_only'] &&
            $cookies[1]['secure'] &&
            $cookies[1]['http_only'] &&
            $cookies[1]['same_site'] === \Hacklar\SameSite::LAX &&
            $cookies[1]['max_age'] === 3600 &&
            $cookies[1]['expires'] is nonnull,
        'Mixed-case Set-Cookie lines preserve valid cookie values and attributes',
    );
    $notReplayed = await $unseeded->get('/private/check');
    invariant(
        $notReplayed->body() === '' &&
            C\is_empty($notReplayed->cookies()->toArray()),
        'An ordinary response jar is scoped to its own exchange',
    );

    $pending = (new Client\PendingRequest($wire, $base))
        ->withCookies(dict['seed' => 'yes'], 'example.test');
    $received = await $pending->get('/private/set');
    $scoped = await $pending->get('/private/check');
    $outside = await $pending->get('/privately');
    $normalized = await $pending->get('/private/../public');
    invariant(
        $received->body() === 'seed=yes' &&
            $scoped->body() ===
                'sid=private; seed=yes; sid=global; peer=valid' &&
            $outside->body() === 'seed=yes; sid=global; peer=valid' &&
            $normalized->body() === $outside->body(),
        'Replayed cookies respect domain and path boundaries, with narrower paths first',
    );

    await $pending->get('/private/remove');
    $removed = await $pending->get('/private/check');
    invariant(
        $removed->body() === $outside->body() &&
            C\count($received->cookies()->toArray()) === 4,
        'Expiry only removes the matching scope, leaving older response snapshots intact',
    );
    invariant(
        ($removed->cookies()->getCookieByName('SID')['value'] ?? null) ===
            'global',
        'Lookup returns the remaining cookie by name',
    );

    $retried = await $pending->retry(2)->get('/retry');
    invariant(
        Str\contains($retried->body(), 'retry=next'),
        'A cookie received on a failed attempt applies to its retry',
    );
    $stream = await $pending->ensureSuccessful()->open('GET', '/stream');
    $body = $stream['body'];
    using ($body->closeWhenDisposed()) {
        $sent = await $body->readAllAsync();
        invariant(
            Str\contains($sent, 'retry=next'),
            'Streams send stored cookies',
        );
    }
    $afterStream = await $pending->retry(1)->get('/after-stream');
    invariant(
        Str\contains($afterStream->body(), 'streamed=yes'),
        'Headers received on streams update the pending request cookie jar',
    );

    $http = (new Client\PendingRequest($wire, 'http://api.example.test'))
        ->withCookies(dict['wrong' => 'domain'], 'outside.test')
        ->withHeaders(dict['Cookie' => 'manual=yes']);
    $insecure = await $http->get('/private/set');
    $secureCookieSuppressed = await $http->get('/private/check');
    invariant(
        $insecure->body() === 'manual=yes' &&
            $secureCookieSuppressed->body() === 'sid=global; peer=valid',
        'An unrelated seed cannot replace an explicit header and Secure cookies require HTTPS',
    );
}

async function http_client_fluent_requests(): Awaitable<void> {
    $rawAttempts = new \HH\Lib\Ref(0);
    $wire = new \Hacklar\Testing\FakeHttpClient($request ==> {
        $retry = false;
        if (Str\ends_with($request['url'], '/bytes')) {
            $rawAttempts->value++;
            $retry = $rawAttempts->value === 1;
        }
        return shape('status' => $retry ? 503 : 200, 'body' => 'ok');
    });
    $request = new Client\PendingRequest($wire, 'https://client.test/v1');
    $data = new DataProjectionArrayable();
    $created = await $request->acceptJson()->post('/create', $data);
    $replaced = await $request->asForm()
        ->put('/form', dict['text' => 'a b', 'items' => vec[1, 2]]);
    $updated = await $request->patch('/typed', $data);
    $filtered = await $request->asJson()->query('/filter', dict['limit' => 2]);
    $cleared = await $request->delete('/empty');
    $deleted = await $request->delete('/selected', dict['id' => 7]);
    $head = await $request->head('/resource?single=1', dict['search' => 'a b']);
    invariant(
        C\every(
            vec[
                $created,
                $replaced,
                $updated,
                $filtered,
                $cleared,
                $deleted,
                $head,
            ],
            $response ==> $response->successful(),
        ),
        'All fluent verbs return the transport response',
    );
    $sent = $wire->sent();
    invariant(
        $sent[0]['method'] === 'POST' &&
            $sent[0]['body'] === '{"json-only":17}' &&
            ($sent[0]['headers']['accept'] ?? null) === 'application/json' &&
            ($sent[0]['headers']['content-type'] ?? null) ===
                'application/json' &&
            $sent[1]['method'] === 'PUT' &&
            $sent[1]['body'] === 'text=a+b&items%5B0%5D=1&items%5B1%5D=2' &&
            ($sent[1]['headers']['content-type'] ?? null) ===
                'application/x-www-form-urlencoded' &&
            $sent[2]['method'] === 'PATCH' &&
            $sent[2]['body'] === 'typed=9' &&
            $sent[3]['method'] === 'QUERY' &&
            $sent[3]['body'] === '{"limit":2}' &&
            $sent[4]['method'] === 'DELETE' &&
            $sent[4]['body'] is null &&
            $sent[5]['method'] === 'DELETE' &&
            $sent[5]['body'] === '{"id":7}' &&
            $sent[6]['method'] === 'HEAD' &&
            $sent[6]['url'] === 'https://client.test/v1/resource?search=a%20b',
        'Fluent verbs send the selected encoding, request headers and query',
    );

    $bytes = "before\0after";
    await $request->retry(2)
        ->withBody($bytes, 'application/octet-stream')
        ->post('/bytes');
    $reply = await $request->retry(1)
        ->withBody('chunk', 'text/plain')
        ->open('PATCH', '/stream');
    $reply['body']->close();
    await $request->get('/next');
    $sent = $wire->sent();
    invariant(
        $rawAttempts->value === 2 &&
            $sent[7]['body'] === $bytes &&
            $sent[8]['body'] === $bytes &&
            ($sent[8]['headers']['content-type'] ?? null) ===
                'application/octet-stream' &&
            $sent[9]['body'] === 'chunk' &&
            ($sent[9]['headers']['content-type'] ?? null) === 'text/plain' &&
            $sent[10]['body'] is null,
        'A pending raw body survives its retries and is consumed once by each send',
    );
}

async function http_client_multipart_requests(): Awaitable<void> {
    $attempts = new \HH\Lib\Ref(0);
    $wire = new \Hacklar\Testing\FakeHttpClient($request ==> {
        $upload = Str\ends_with($request['url'], '/upload');
        if ($upload) $attempts->value++;
        $retry = $upload && $attempts->value === 1;
        return shape('status' => $retry ? 503 : 200, 'body' => 'accepted');
    });
    $pending = (new Client\PendingRequest($wire, 'https://client.test'))
        ->asForm()
        ->retry(2);
    $payload = "\0\xffbinary";
    $file = new IO\MemoryHandle('skip'.$payload);
    using ($file->closeWhenDisposed()) {
        $file->seek(4);
        $uploaded = await $pending
            ->attach('file', $file, 'example.bin', dict[
                'Content-Type' => 'application/octet-stream',
                'X-Field-Info' => 'file header',
            ])
            ->attach(vec[shape('name' => 'file', 'contents' => 'second file')])
            ->post('/upload', new DataProjectionArrayable());
        invariant(
            $uploaded->successful() &&
                $file->tell() === 4 + Str\length($payload),
            'Multipart reads the remaining handle bytes without closing it',
        );
    }
    $received = await $pending
        ->attach('only', 'stream request')
        ->open('PATCH', '/stream');
    $stream = $received['body'];
    using ($stream->closeWhenDisposed()) {
        $body = await $stream->readAllAsync();
        invariant(
            $body === 'accepted',
            'Open still exposes a readable response',
        );
    }
    await $pending->delete('/after');
    await $pending->asMultipart()->post('/formatted', dict[
        'Enabled' => true,
        'empty' => null,
        'value' => shape(
            'name' => 'tag',
            'contents' => 'x y',
            'headers' => dict['X-Meta' => 'part'],
        ),
    ]);

    $sent = $wire->sent();
    $body = $sent[0]['body'] ?? '';
    $contentType = $sent[0]['headers']['content-type'] ?? '';
    $prefix = 'multipart/form-data; boundary=';
    $boundary = Str\strip_prefix($contentType, $prefix);
    invariant(
        Str\starts_with($contentType, $prefix) &&
            $boundary !== '' &&
            Str\starts_with(
                $body,
                '--'.
                $boundary.
                "\r\nContent-Disposition: form-data; name=\"typed\"\r\n\r\n9\r\n",
            ) &&
            Str\contains(
                $body,
                "name=\"file\"; filename=\"example.bin\"\r\n".
                "Content-Type: application/octet-stream\r\n".
                "X-Field-Info: file header\r\n\r\n".
                $payload.
                "\r\n",
            ) &&
            Str\contains($body, "name=\"file\"\r\n\r\nsecond file\r\n") &&
            Str\ends_with($body, '--'.$boundary."--\r\n") &&
            $sent[0] === $sent[1],
        'Arrayable fields and repeated files use matching boundaries and exact retry bytes',
    );
    invariant(
        $sent[2]['method'] === 'PATCH' &&
            Str\contains(
                $sent[2]['body'] ?? '',
                "name=\"only\"\r\n\r\nstream request\r\n",
            ) &&
            !Str\contains($sent[2]['body'] ?? '', 'second file') &&
            Str\starts_with(
                $sent[2]['headers']['content-type'] ?? '',
                $prefix,
            ) &&
            $sent[3]['body'] is null &&
            Str\contains(
                $sent[4]['body'] ?? '',
                "name=\"Enabled\"\r\n\r\n1\r\n",
            ) &&
            Str\contains(
                $sent[4]['body'] ?? '',
                "name=\"empty\"\r\n\r\n\r\n",
            ) &&
            Str\contains(
                $sent[4]['body'] ?? '',
                "name=\"tag\"\r\nX-Meta: part\r\n\r\nx y\r\n",
            ),
        'Queued parts are consumed once by buffered and streamed requests',
    );

    try {
        await $pending->attach('file', 'bad', null, dict[
            'X-Unsafe' => "line\r\nX-Injected: yes",
        ])
            ->post('/invalid');
        invariant_violation(
            'An invalid multipart header reached the transport',
        );
    } catch (\HH\InvariantException $exception) {
        invariant(
            $exception->getMessage() === 'Invalid multipart header' &&
                C\count($wire->sent()) === 5,
            'Part headers cannot add new lines to the request',
        );
    }

    list($reader, $writer) = IO\pipe();
    using ($reader->closeWhenDisposed(), $writer->closeWhenDisposed()) {
        try {
            await $pending->attach('stalled', $reader)
                ->totalTimeout(25)
                ->post('/deadline');
            invariant_violation(
                'Stalled attachment exceeded the request budget',
            );
        } catch (Client\ConnectionException $exception) {
            invariant(
                $exception->getCode() === \CURLE_OPERATION_TIMEDOUT &&
                    C\count($wire->sent()) === 5,
                'The total timeout includes reading attachment bytes',
            );
        }
    }
    await $pending->totalTimeout(0)
        ->asJson()
        ->post('/next', dict['ok' => true]);
    invariant(
        $wire->sent()[5]['body'] === '{"ok":true}',
        'A failed multipart preparation cannot leak pending parts',
    );
}

function fluent_string_data(): void {
    $input = new Fluent(dict[
        'data' => dict[
            'id' => 5,
            'number' => 1.5,
            'label' =>
                \Illuminate\Auth\Access\Response::deny('Question denied'),
            'code' => '005',
        ],
        'true' => true,
        'false' => false,
        'nil' => null,
        'empty' => '',
        'list' => vec[1],
    ]);
    $calls = new \HH\Lib\Ref(0);
    $default = () ==> {
        $calls->value++;
        return 'fallback';
    };
    invariant(
        $input->str('data.id', $default, true)->toString() === '5' &&
            $input->string('data.number')->toString() === '1.5' &&
            $input->string('data.label', $default, true)->toString() ===
                'Question denied' &&
            $input->string('data.code')->toString() === '005' &&
            $input->string('true')->toString() === '1' &&
            $input->string('false')->toString() === '' &&
            $input->string('nil', $default)->toString() === '' &&
            $input->string('empty', $default, true)->toString() === '' &&
            $calls->value === 0,
        'String accessors retain text, stringify scalars and stringable objects, and distinguish null from a missing key',
    );
    invariant(
        $input->str('list', $default, true)->toString() === 'fallback' &&
            $input->string('false', 'default', true)->toString() ===
                'default' &&
            $input->str('missing', $default)->toString() === 'fallback' &&
            $input->string('nil', $default, true)->toString() === 'fallback' &&
            $calls->value === 3,
        'Strict text falls back for unsupported input and evaluates each lazy default once',
    );
    $rejected = false;
    try {
        invariant(
            $input->string('list')->toString() === '',
            'Expected unsupported text input to throw',
        );
    } catch (\InvalidArgumentException $_) {
        $rejected = true;
    }
    invariant($rejected, 'Compound values require an explicit text conversion');
}

function fluent_date_data(): void {
    $mutable = new \DateTime('2024-11-03T01:30:00.123456-05:00');
    $mutable->setTimezone(new \DateTimeZone('America/New_York'));
    $data = new Fluent(dict[
        'mutable' => $mutable,
        'epoch' => 0,
        'fraction' => -1.25,
        'numericText' => '@1.125',
        'typedFormat' => 1975,
    ]);
    $snapshot = $data->date('mutable', null, 'UTC');
    $mutable->setDate(2025, 1, 1);
    invariant(
        $snapshot?->format('Y-m-d H:i:s.u P e') ===
            '2024-11-03 01:30:00.123456 -05:00 America/New_York' &&
            $data->date('epoch', null, 'Europe/Paris')
                ?->format('Y-m-d H:i:s P') ===
                '1970-01-01 00:00:00 +00:00' &&
            $data->date('fraction')?->format('Y-m-d H:i:s.u') ===
                '1969-12-31 23:59:58.750000' &&
            $data->date('numericText')?->format('U.u') === '1.125000' &&
            $data->date('typedFormat', '!Y', 'UTC')?->format('Y-m-d') ===
                '1975-01-01',
        'Fluent dates snapshot mutable dates and accept numeric epoch values and formats',
    );
}

function verify_fluent_response(): void {
    $response = new Client\Response(shape(
        'status' => 200,
        'body' =>
            '{"user":{"name":"Ada","note":null},"token":18446744073709551616}',
    ));
    $fluent = $response->fluent();
    $user = $fluent->scope('user');
    invariant(
        $fluent->get('user.name') === 'Ada' &&
            $fluent->has('user.note') &&
            $fluent->integer('user.note', 7, true) === 7 &&
            $fluent->all('user.name', 'missing') ===
                dict['user' => dict['name' => 'Ada'], 'missing' => null] &&
            $user->value('note', 'fallback') is null &&
            $user->value('missing', () ==> 'fallback') === 'fallback' &&
            $user->scope('missing', dict['enabled' => true])
                ->value('enabled') ===
                true &&
            $response->fluent('token', \JSON_BIGINT_AS_STRING)->value(0) ===
                '18446744073709551616',
        'Fluent responses support path lookup, scope and decoding flags',
    );
    $edited = $user->set('name', 'Grace')->fill(dict['literal.path' => 2]);
    invariant(
        $edited === $user &&
            $edited->value('literal.path') === 2 &&
            $edited->get('literal.path', 'missing') === 'missing' &&
            $edited->getAttributes() === $edited->toArray() &&
            $fluent->get('user.name') === 'Ada' &&
            $response->fluent('user')->get('name') === 'Ada',
        'Editing a fluent projection preserves the original response and parent scope',
    );
    $list = Fluent::make(vec[1, 2]);
    invariant(
        $list->isNotEmpty() &&
            $list->toJson() === '[1,2]' &&
            $response->fluent('missing')->isEmpty() &&
            $response->fluent('missing')->toJson() === '[]' &&
            $fluent->toPrettyJson(\JSON_UNESCAPED_UNICODE) !==
                $fluent->toJson(),
        'Fluent JSON preserves list and empty-array serialization',
    );
}

final class DataProjectionArrayable
    implements Arrayable<string, int>, \JsonSerializable {
    public function toArray(): dict<string, int> {
        return dict['typed' => 9];
    }

    public function jsonSerialize(): dict<string, int> {
        return dict['json-only' => 17];
    }
}

final class DataProjectionJson implements \JsonSerializable {
    public function jsonSerialize(): vec<int> {
        return vec[3, 4];
    }
}

final class DataProjectionProperties {
    public int $plain = 5;
}

function fluent_data_projections(): void {
    $resource = \fopen('php://temp', 'w+b') as resource;
    try {
        $object = new DataProjectionProperties();
        $data = Fluent::make(dict[
            'typed' => new DataProjectionArrayable(),
            'keyed' => new Map(dict[9 => null, 'raw' => vec[1, 2]]),
            'json' => new DataProjectionJson(),
            'object' => $object,
            'nested' => dict['enabled' => false, 'nil' => null],
            'handle' => $resource,
        ]);
        foreach (
            dict[
                'typed' => dict['typed' => 9],
                'keyed' => dict[9 => null, 'raw' => vec[1, 2]],
                'json' => dict[0 => 3, 1 => 4],
                'object' => dict['plain' => $object->plain],
                'nested.nil' => dict[],
                'missing' => dict[],
            ] as $key => $expected
        ) {
            invariant(
                $data->array($key) === $expected &&
                    $data->collect($key)->all() === $expected,
                'Fluent projects the data at %s into a native dict',
                $key,
            );
        }
        $keys = vec['nested.enabled', 'nested.nil', 'absent'];
        invariant(
            $data->array() === $data->all() &&
                $data->collect()->all() === $data->all() &&
                $data->array($keys) ===
                    dict['nested' => dict['enabled' => false, 'nil' => null]] &&
                $data->collect($keys)->all() === $data->only($keys) &&
                $data->array('handle') === dict[0 => $resource],
            'Key lists preserve nested selection and array wraps raw resources',
        );
        try {
            $data->collect('handle');
            invariant_violation('A resource cannot be collected');
        } catch (\InvalidArgumentException $error) {
            invariant(
                $error->getMessage() ===
                    'Items cannot be represented by a scalar value.',
                'Collection projection rejects a raw resource',
            );
        }
    } finally {
        \fclose($resource);
    }
}

async function http_client_response_contract(): Awaitable<void> {
    $wire = new \Hacklar\Testing\FakeHttpClient(
        $_ ==> shape(
            'status' => 201,
            'body' =>
                '{"items":[{"name":"one","note":null}],"big":18446744073709551616}',
            'headers' => dict[
                'Content-Type' => vec['application/json'],
                'X-Multiple' => vec['first', 'second'],
                'x-multiple' => vec['third'],
            ],
        ),
    );
    $response = await (new Client\PendingRequest($wire, 'https://parity.test'))
        ->get('/json');

    invariant(
        $response->created() &&
            $response->successful() &&
            !$response->failed() &&
            $response->header('x-MULTIPLE') === 'first, second, third' &&
            $response->header('missing') === '' &&
            ($response->headers()['X-Multiple'] ?? null) ===
                vec['first', 'second', 'third'] &&
            $response->__toString() === $response->body(),
        'Buffered responses expose the body and case-insensitive multi-value headers',
    );
    $legacy = \Hacklar\HttpResponses::toShape($response);
    invariant(
        $legacy['status'] === 201 &&
            $legacy['body'] === $response->body() &&
            ($legacy['headers']['Content-Type'] ?? null) ===
                vec['application/json'],
        'The extension projects an explicit transport shape',
    );
    invariant(
        $response->json() is dict<_, _> &&
            $response->json('items.0.name') === 'one' &&
            $response->json('items.0.note', 'default') is null &&
            $response->json('items.1.note', 'default') === 'default',
        'JSON paths distinguish missing values from explicit null',
    );
    invariant(
        $response->collect()->all() === $response->json() &&
            $response->collect('items')->all() ===
                dict[0 => dict['name' => 'one', 'note' => null]] &&
            $response->collect('items.0')->all() ===
                dict['name' => 'one', 'note' => null] &&
            $response->collect('items.*.name')->all() === dict[0 => 'one'] &&
            $response->collect('items.0.name')->all() === dict[0 => 'one'] &&
            $response->collect('items.0.note')->all() === dict[] &&
            $response->collect('missing')->all() === dict[] &&
            $response->collect('big', \JSON_BIGINT_AS_STRING)->all() ===
                dict[0 => '18446744073709551616'],
        'Collect preserves JSON keys, path selection and decoding flags',
    );
    try {
        Client\Response::$defaultJsonDecodingFlags = \JSON_BIGINT_AS_STRING;
        invariant(
            $response->json('big') === '18446744073709551616' &&
                $response->json('big', null, 0) is float,
            'Changing JSON flags invalidates the cached decoding',
        );
    } finally {
        Client\Response::flushState();
    }
    $malformed =
        new Client\Response(shape('status' => 200, 'body' => 'broken'));
    invariant(
        $malformed->json() is null && $malformed->json('key', 42) === 42,
        'Malformed JSON returns null or the fallback',
    );
    $false = new Client\Response(shape('status' => 200, 'body' => 'false'));
    invariant(
        $false->collect()->all() === dict[0 => false] &&
            $malformed->collect()->all() === dict[],
        'Collect retains false scalars and normalizes malformed JSON to an empty dict',
    );
    $nested = new Client\Response(shape(
        'status' => 200,
        'body' =>
            '{"groups":[{"users":[{"id":1},{"id":2}]},{"users":[{"id":3}]},{}],"items":{"*":"literal","{last}":"escaped"}}',
    ));
    invariant(
        $nested->json('groups.*.users.*.id') === vec[1, 2, 3] &&
            $nested->json('groups.*.users.{last}.id') === vec[2, 3, null] &&
            $nested->json('groups.{first}.users.{last}.id') === 2 &&
            $nested->json('items.\\*') === 'literal' &&
            $nested->json('items.\\{last}') === 'escaped' &&
            $nested->json('missing', () ==> 'computed') === 'computed' &&
            \is_object($nested->object()) &&
            \is_object($nested->object(0)),
        'JSON wildcard and positional selectors use Laravel data lookup behavior',
    );
    http_client_status_contract();
    http_client_error_contract($response);
    await http_client_exception_message_contract();
}

async function http_client_exception_message_contract(): Awaitable<void> {
    $wire = new \Hacklar\Testing\FakeHttpClient(
        $_ ==> shape(
            'status' => 422,
            'reason' => 'Custom Failure',
            'protocol_version' => '2',
            'headers' => dict['Set-Cookie' => vec['first=1', 'second=2']],
            'body' => 'fixture error',
        ),
    );
    $request = new Client\PendingRequest($wire, 'https://parity.test');
    $message = 'HTTP request returned status code 422';
    try {
        Client\RequestException::truncateAt(7);
        $global = (await $request->get('/invalid'))->toException() as nonnull;
        invariant(
            $global->getMessage() === $message.":\nfixture (truncated...)\n",
            'The global truncation policy summarizes the buffered body',
        );
        Client\RequestException::truncateAt(3);
        invariant(
            !$global->report() &&
                $global->hasBeenSummarized &&
                $global->getMessage() === $message.":\nfix (truncated...)\n",
            'Report recomputes the summary from the current global policy once',
        );
        Client\RequestException::dontTruncate();
        $limited = await $request->truncateExceptionsAt(5)->get('/invalid');
        invariant(
            $limited->toException()?->getMessage() ===
                $message.":\nfixtu (truncated...)\n",
            'Pending request policy overrides the global setting',
        );
        $full = await $request->dontTruncateExceptions()->get('/invalid');
        invariant(
            $full->toException()?->getMessage() ===
                $message.
                ":\nHTTP/2 422 Custom Failure\r\n".
                "Set-Cookie: first=1\r\nSet-Cookie: second=2\r\n\r\nfixture error\n",
            'Untruncated messages contain the status line, headers and body',
        );
    } finally {
        Client\RequestException::truncate();
    }

    $binary = new Client\Response(shape('status' => 422, 'body' => "\x00\xff"));
    invariant(
        $binary->toException()?->getMessage() === $message &&
            $binary->reason() === 'Unprocessable Entity',
        'Binary bodies are omitted from summaries and missing status text has a default',
    );
}

function http_client_status_contract(): void {
    $statusMethods = dict[
        200 => (Client\Response $response) ==> $response->ok(),
        201 => (Client\Response $response) ==> $response->created(),
        202 => (Client\Response $response) ==> $response->accepted(),
        204 => (Client\Response $response) ==> $response->noContent(),
        301 => (Client\Response $response) ==> $response->movedPermanently(),
        302 => (Client\Response $response) ==> $response->found(),
        304 => (Client\Response $response) ==> $response->notModified(),
        400 => (Client\Response $response) ==> $response->badRequest(),
        401 => (Client\Response $response) ==> $response->unauthorized(),
        402 => (Client\Response $response) ==> $response->paymentRequired(),
        403 => (Client\Response $response) ==> $response->forbidden(),
        404 => (Client\Response $response) ==> $response->notFound(),
        408 => (Client\Response $response) ==> $response->requestTimeout(),
        409 => (Client\Response $response) ==> $response->conflict(),
        422 => (Client\Response $response) ==>
            $response->unprocessableContent(),
        429 => (Client\Response $response) ==> $response->tooManyRequests(),
    ];
    $other = new Client\Response(shape('status' => 418, 'body' => ''));
    foreach ($statusMethods as $status => $matches) {
        invariant(
            $matches(
                new Client\Response(shape('status' => $status, 'body' => '')),
            ) &&
                !$matches($other),
            'The status predicate matches its HTTP code',
        );
    }
    $empty = new Client\Response(shape('status' => 205, 'body' => ''));
    $body = new Client\Response(shape('status' => 204, 'body' => ' '));
    invariant(
        $empty->noContent(205) && !$empty->noContent() && !$body->noContent(),
        'No content requires both the expected code and an empty response body',
    );
}

function http_client_error_contract(Client\Response $success): void {
    $redirect = new Client\Response(shape('status' => 302, 'body' => ''));
    $client = new Client\Response(
        shape('status' => 422, 'body' => '{"error":"invalid"}'),
    );
    $server =
        new Client\Response(shape('status' => 503, 'body' => 'unavailable'));
    $errors = new \HH\Lib\Ref(0);
    $count = $_response ==> {
        $errors->value++;
    };
    invariant(
        $redirect->redirect() &&
            !$redirect->failed() &&
            $redirect->toException() is null &&
            $client->clientError() &&
            !$client->serverError() &&
            $server->serverError() &&
            !$server->clientError() &&
            $success->onError($count)->successful() &&
            $client->onError($count)->failed() &&
            $errors->value === 1,
        'Errors invoke onError and redirects remain distinct from successful responses',
    );
    invariant(
        $success->throw()->successful() &&
            $client->throwIf(false)->failed() &&
            $client->throwUnless($response ==> $response->unprocessableEntity())
                ->failed() &&
            $redirect->throwUnlessStatus(302)->redirect() &&
            $client->throwIfServerError()->failed() &&
            $server->throwIfClientError()->failed(),
        'Throw helpers preserve the response when their conditions do not match',
    );
    $observed = new \HH\Lib\Ref<?Client\RequestException>(null);
    $thrown = verify_response_exception(
        $client,
        () ==> $client->throwIf(
            $response ==> $response->json('error') === 'invalid',
            ($response, $error) ==> {
                invariant(
                    $response->status() === 422,
                    'The throw callback receives the response',
                );
                $observed->value = $error;
            },
        ),
    );
    invariant(
        $observed->value is nonnull &&
            \spl_object_hash($thrown) === \spl_object_hash($observed->value),
        'The callback receives the exception that is subsequently thrown',
    );
    verify_response_exception($client, () ==> $client->throwIfClientError());
    verify_response_exception($server, () ==> $server->throwIfServerError());
    verify_response_exception($redirect, () ==> $redirect->throwIfStatus(302));
    verify_response_exception(
        $redirect,
        () ==> $redirect->throwUnlessStatus(
            ($status, $response) ==> $response->successful() && $status === 200,
        ),
    );
}

function verify_response_exception(
    Client\Response $response,
    (function(): Client\Response) $run,
): Client\RequestException {
    try {
        $run();
        invariant_violation('The response should have thrown');
    } catch (Client\RequestException $error) {
        invariant(
            \spl_object_hash($error->response) ===
                \spl_object_hash($response) &&
                $error->getCode() === $response->status(),
            'HTTP exceptions preserve the response identity and HTTP status code',
        );
        return $error;
    }
}
