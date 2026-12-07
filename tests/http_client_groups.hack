namespace Hacklar\Test;

use namespace HH\Lib\{C, Math, Vec};
use type HH\Lib\Ref;
use type Illuminate\Http\Client\{
    Batch,
    BatchInProgressException,
    ConnectionException,
    Factory,
    PendingRequest,
    Pool,
    Request,
    RequestException,
    Response,
    StrayRequestException,
};
use type Illuminate\Support\Defer\DeferredCallbackCollection;
use type Hacklar\Testing\FakeHttpClient;

<<__EntryPoint>>
async function http_client_groups_tests(): Awaitable<void> {
    $active = new Ref(0);
    $peak = new Ref(0);
    $starts = new Ref<vec<string>>(vec[]);
    $http = (new Factory())->globalOptions(shape(
        'base_uri' => 'https://requests.test',
        'headers' => dict['X-Global' => 'shared'],
    ));
    $http->fake(async (Request $request) ==> {
        $url = $request->url();
        $active->value++;
        $peak->value = Math\maxva($peak->value, $active->value);
        $starts->value[] = $url;
        try {
            if ($url === 'https://requests.test/slow')
                await \HH\Asio\usleep(25000);
            if ($url === 'https://requests.test/lost')
                throw new ConnectionException('Connection lost');
            if ($url === 'https://requests.test/failed')
                return Factory::response('unavailable', 503);
            if ($url === 'https://requests.test/redirect')
                return Factory::response('', 302);
            return Factory::response($request->method(), 200);
        } finally {
            $active->value--;
        }
    });

    $pool = await $http->pool(
        $group ==> {
            $group->as('slow')->get('/slow');
            $group->as('fast')
                ->using($pending ==> {
                    $pending->withHeaders(dict['X-Request' => 'fast']);
                })
                ->get('/fast', dict['page' => '2']);
            $group->post('/posts', dict['title' => 'Notes']);
            $group->as('lost')->get('/lost');
            $group->as('httpError')
                ->using($pending ==> {
                    $pending->ensureSuccessful();
                })
                ->get('/failed');
        },
        2,
    );
    invariant(
        $peak->value === 2 &&
            C\count($starts->value) === 5 &&
            $active->value === 0,
        'At most two requests run simultaneously and every request settles',
    );
    invariant(
        C\first_key($pool) === 'fast' &&
            ($pool['slow'] ?? null) is Response &&
            ($pool['lost'] ?? null) is ConnectionException &&
            ($pool['httpError'] ?? null) is RequestException,
        'Pool returns keyed responses and errors in completion order',
    );
    $http->assertSent(
        ($request, $_response) ==>
            $request->url() === 'https://requests.test/fast?page=2' &&
            $request->hasHeader('x-request', 'fast') &&
            $request->hasHeader('x-global', 'shared'),
    );
    $http->assertSent(
        ($request, $_response) ==>
            $request->url() === 'https://requests.test/posts' &&
            !$request->hasHeader('x-request'),
    );

    $ordered = await $http->withHeaders(dict['X-Only-Parent' => 'value'])
        ->pool(
            $group ==> {
                $group->get('/slow', dict[]);
                $group->as('first')->head('/head', dict['probe' => 'yes']);
                $group->put('/put', dict['value' => 1]);
                $group->patch('/patch', dict['value' => 2]);
                $group->delete('/delete', dict['value' => 3]);
                $group->query('/query', dict['value' => 4]);
                $group->newRequest()->send('OPTIONS', '/options', 'body');
                $group->head('/head', dict['probe' => 'other']);
            },
            null,
        );
    invariant(
        Vec\keys($ordered) === vec[0, 'first', 1, 2, 3, 4, 5, 6],
        'Eager pool mode keeps definition order and both types of keys',
    );
    foreach (
        dict[
            'first' => 'HEAD',
            1 => 'PUT',
            2 => 'PATCH',
            3 => 'DELETE',
            4 => 'QUERY',
            5 => 'OPTIONS',
            6 => 'HEAD',
        ] as $key => $verb
    ) {
        $result = $ordered[$key] ?? null;
        invariant(
            $result is Response && $result->body() === $verb,
            'Each typed verb uses its own pending request',
        );
    }
    $http->assertNotSent(
        ($request, $_response) ==> $request->hasHeader('x-only-parent'),
    );
    $query = await $http->query('/query', dict['explicit' => true]);
    invariant($query->body() === 'QUERY', 'The factory exposes the query verb');

    $upstream = new FakeHttpClient(
        $request ==> shape('status' => 204, 'body' => $request['url']),
    );
    $direct = new PendingRequest($upstream, 'https://transport.test/v1');
    $native = await $direct->pool($group ==> {
        $group->get('/resource');
    });
    $resource = $native[0] ?? null;
    invariant(
        $resource is Response &&
            $resource->body() === 'https://transport.test/v1/resource',
        'An independent pending request retains its transport and base URL',
    );
    $startsBeforeInvalid = C\count($starts->value);
    try {
        await $http->pool($group ==> {
            $group->get('/valid');
            $group->as('missing');
        });
        invariant_violation('An incomplete queued request should fail');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'A pool entry needs an HTTP request' &&
                C\count($starts->value) === $startsBeforeInvalid,
            'Every pool entry is validated before any work starts',
        );
    }
    $stray = (new Factory())->preventStrayRequests();
    $blocked = await $stray->pool($group ==> {
        $group->get('https://blocked.test');
    });
    invariant(
        ($blocked[0] ?? null) is StrayRequestException,
        'Stray enforcement still applies inside a group',
    );
    try {
        await $stray->pool(
            $group ==> {
                $group->get('https://blocked.test');
            },
            null,
        );
        invariant_violation('A stray request rejects an eager pool');
    } catch (StrayRequestException $_failure) {
    }

    $events = new Ref<vec<string>>(vec[]);
    $batch = $http->createPendingRequest()
        ->batch($group ==> {
            $group->as('slow')->get('/slow');
            $group->as('unavailable')->get('/failed');
            $group->as('lost')->get('/lost');
            $group->get('/redirect');
        })
        ->concurrency(2)
        ->before($group ==> {
            invariant(
                $group->pendingRequests() === 4 &&
                    $group->processedRequests() === 0,
                'Batch initializes counts before sending',
            );
            $events->value[] = 'before';
            try {
                $group->get('/blocked');
                invariant_violation('Cannot change a live batch');
            } catch (BatchInProgressException $_error) {
                $events->value[] = 'mutation rejected';
            }
        })
        ->progress(($group, $key, $response) ==> {
            invariant(
                $group->processedRequests() > 0 && $response->ok(),
                'Progress sees the settled request',
            );
            $events->value[] = 'progress:'.(string)$key;
        })
        ->catch(($group, $key, $failure) ==> {
            invariant(
                $group->hasFailures() &&
                    (
                        $failure is ConnectionException ||
                        ($failure is Response && $failure->status() === 503)
                    ),
                'Catch receives the request response or transport exception',
            );
            $events->value[] = 'catch:'.(string)$key;
        })
        ->then(($_group, $_results) ==> {
            $events->value[] = 'then';
        })
        ->finally(($group, $results) ==> {
            invariant(
                $group->pendingRequests() === 0 && C\count($results) === 4,
                'Finally sees the settled batch',
            );
            $events->value[] = 'finally';
        });
    invariant(
        !$batch->finished() &&
            $batch->totalRequests() === 4 &&
            $batch->pendingRequests() === 4,
        'Batch setup queues work without marking it finished',
    );
    $replies = await $batch->send();
    $finishedAt = $batch->finishedAt();
    invariant(
        Vec\keys($replies) === vec['slow', 'unavailable', 'lost', 0] &&
            $batch->processedRequests() === 4 &&
            $batch->failedRequests() === 2 &&
            $batch->finished() &&
            $finishedAt is nonnull &&
            $finishedAt >= $batch->createdAt() &&
            $events->value ===
                vec[
                    'before',
                    'mutation rejected',
                    'catch:unavailable',
                    'catch:lost',
                    'progress:slow',
                    'finally',
                ],
        'Batch results preserve definition order and callbacks track outcomes',
    );

    $success = $http->batch($group ==> {
        $group->as('ok')->get('/ok');
    })
        ->then(($group, $results) ==> {
            invariant(
                $group->processedRequests() === 1 &&
                    ($results['ok'] ?? null) is Response,
                'Then sees all successful results',
            );
            $events->value[] = 'then success';
        });
    $deferred = new DeferredCallbackCollection();
    $success->defer($deferred);
    invariant(!$success->finished(), 'Deferring does not start the batch');
    await $deferred->run();
    invariant(
        $success->finished() && C\last($events->value) === 'then success',
        'The deferred batch runs in its request lifecycle',
    );
}
