namespace Lara\Test;

use namespace HH\Lib\{C, Ref, Str};
use namespace Illuminate\Http\Client;

<<__EntryPoint>>
async function http_client_parity_tests(): Awaitable<void> {
  $counts = new \HH\Lib\Ref<dict<string, int>>(dict[]);
  $wire = new \Lara\Testing\FakeHttpClient($request ==> {
    $url = $request['url'];
    $count = ($counts->value[$url] ?? 0) + 1;
    $counts->value[$url] = $count;
    if (Str\ends_with($url, '/transport'))
      throw new Client\ConnectionException('Disconnected');
    $status = Str\ends_with($url, '/redirect')
      ? 302
      : (Str\ends_with($url, '/always') || $count < 3 ? 422 : 200);
    return shape('status' => $status, 'body' => 'attempt '.(string)$count);
  });
  $pending = new Client\PendingRequest($wire, 'https://parity.test');
  $alias = $pending;
  $configured = $pending->withHeaders(dict['X-Parity' => 'set'])->retry(3);
  $post = await $alias->send('POST', '/post', 'purchase');
  invariant(
    \spl_object_hash($configured) === \spl_object_hash($pending) &&
      $post['status'] === 200 &&
      ($wire->sent()[2]['headers']['x-parity'] ?? null) === 'set' &&
      !C\contains_key($wire->sent()[0]['headers'], 'idempotency-key'),
    'Configuration mutates the shared pending request and explicit retries cover POST',
  );
  try {
    await $pending->get('/always');
    invariant_violation('Exhausted retries must throw by default');
  } catch (Client\RequestException $error) {
    invariant(
      $error->response['status'] === 422 &&
        ($counts->value['https://parity.test/always'] ?? 0) === 3,
      'Exhaustion carries the last response',
    );
  }
  $pending->retry(2, 0, null, false);
  $failure = await $pending->get('/always');
  invariant(
    $failure['status'] === 422 &&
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
    $callback['status'] === 200 &&
      $calls->value === 2 &&
      ($sent[C\count($sent) - 1]['headers']['x-retry'] ?? null) === 'changed',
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
    $sequence['status'] === 200 &&
      ($counts->value['https://parity.test/sequence'] ?? 0) === 3,
    'Delay arrays specify one additional attempt per entry',
  );
  $pending->retry(3, 0, ($_error, $_request, $_method) ==> false, false);
  $stopped = await $pending->get('/stopped');
  invariant(
    $stopped['status'] === 422 &&
      ($counts->value['https://parity.test/stopped'] ?? 0) === 1,
    'The predicate can stop retries and return the response',
  );
  $pending->retry(3);
  $redirect = await $pending->get('/redirect');
  invariant(
    $redirect['status'] === 302 &&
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
  echo "HTTP client Laravel parity passed\n";
}
