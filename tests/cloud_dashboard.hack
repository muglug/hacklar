namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function dashboard_test(): Awaitable<void> {
    $crypt = new \Illuminate\Encryption\Encrypter(
        '0123456789abcdef0123456789abcdef',
        Hacklar\Cipher::AES256CBC,
    );
    $id = \HH\Lib\Str\repeat('a', 48);
    $first = 'https://cloud.test/jobs?page=1';
    $next = 'https://cloud.test/jobs?page=2';
    $data = dict[
        'queue' => 'events',
        'id' => 7,
        'payload' => \json_encode(
            dict[
                'name' => 'test',
                'id' => $id,
                'payload' => \base64_encode('body'),
            ],
        ) as string,
    ];
    $http = new Hacklar\Testing\FakeHttpClient($request ==> {
        invariant(
            ($request['headers']['Cloud-Encryption-Cipher'] ?? null) ===
                'AES-256-CBC',
            'Cipher header',
        );
        $page = $request['url'] === $first
            ? dict['data' => vec[$data], 'links' => dict['next' => $next]]
            : $data;
        return shape(
            'status' => 200,
            'body' => $crypt->encryptString(\json_encode($page) as string),
        );
    });
    $cloud = new Hacklar\CloudQueue('events', 'tcp://127.0.0.1:1', null);
    $count = new \HH\Lib\Ref(0);
    $publish = async (string $job, string $name, string $payload) ==> {
        invariant(
            $job === $id && $name === 'test' && $payload === 'body',
            'Replay original payload',
        );
        $count->value++;
    };
    invariant(
        await $cloud->retryDashboard(
            $first,
            $http,
            $crypt,
            Hacklar\Cipher::AES256CBC,
            $publish,
        ),
        'Export retried',
    );
    invariant(
        $http->sent()[1]['url'] === $next && $count->value === 2,
        'Paginated and legacy records',
    );
}
