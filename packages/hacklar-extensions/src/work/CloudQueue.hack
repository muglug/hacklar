namespace Hacklar;

use namespace HH\Lib\{Math, Str};
// The runtime agent owns its leases. Completions for those deliveries must
// go back to the agent with the provider's message ID and receipt handle.
final class CloudQueue {
    public function __construct(
        private string $queue,
        private string $events,
        private ?\Hacklar\HttpClient $agent,
    ) {}

    public static function object(string $json): dict<arraykey, mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
    public function usesAgent(): bool {
        return $this->agent is nonnull;
    }

    public async function receive(): Awaitable<?dict<arraykey, mixed>> {
        $agent = $this->agent as nonnull;
        $response =
            await $agent->request('GET', 'http://localhost/next', dict[], null);
        if ($response['status'] === 204) return null;
        invariant(
            $response['status'] === 200,
            'Cloud agent refused next message',
        );
        $message = self::object($response['body']);
        if (($message['messageId'] ?? '') === '') return null;
        $attributes = ($message['attributes'] ?? dict[]) as dict<_, _>;
        return dict[
            'Body' => ($message['body'] ?? null) as string,
            'MessageId' => ($message['messageId'] ?? null) as string,
            'ReceiptHandle' => ($message['receiptHandle'] ?? '') as string,
            'Attributes' => dict[
                'ApproximateReceiveCount' => Math\maxva(
                    1,
                    \Hacklar\Value::integer(
                        $attributes['ApproximateReceiveCount'] ?? 1,
                    ),
                ),
            ],
        ];
    }

    public async function result(
        \Hacklar\QueueJob $job,
        ?int $delay,
    ): Awaitable<void> {
        $agent = $this->agent as nonnull;
        $data = dict[
            'messageId' => $job['agent_id'] ?? '',
            'receiptHandle' => $job['token'],
            'status' => $delay is null ? 'processed' : 'released',
        ];
        if ($delay is nonnull) $data['delay'] = $delay;
        $reply = await $agent->request(
            'POST',
            'http://localhost/result',
            dict['Content-Type' => 'application/json'],
            \json_encode($data) as string,
        );
        invariant(
            $reply['status'] >= 200 && $reply['status'] < 300,
            'Cloud agent refused result',
        );
    }

    public function event(
        string $type,
        ?QueueJob $job = null,
        ?\Throwable $failure = null,
    ): void {
        $now = (float)\microtime(true);
        $data = dict[
            '_cloud_event' => 'queue',
            'queue' => $this->queue,
            'type' => $type,
            'timestamp' => self::timestamp($now),
        ];
        if ($job is nonnull) {
            $start = $job['started'] ?? $now;
            $data['duration_ms'] = (int)(1000 * ($now - $start));
            if ($type === 'failed') {
                $exception = $failure is null
                    ? 'Delivery attempts exhausted'
                    : \get_class($failure).': '.$failure->getMessage();
                $this->send(
                    dict[
                        '_cloud_event' => 'failed_job',
                        'id' => $job['id'],
                        'queue' => $this->queue,
                        'started_at' => self::timestamp($start),
                        'attempts' => $job['attempts'] ?? 1,
                        'job_name' => $job['name'],
                        'exception' => $exception,
                        'exception_preview' => Str\slice($exception, 0, 1000),
                        'payload' => \json_encode(dict[
                            'id' => $job['id'],
                            'name' => $job['name'],
                            'payload' => \base64_encode($job['payload']),
                        ]) as string,
                    ],
                    true,
                );
            }
        }
        $this->send($data, false);
    }

    // Dashboard exports use an authenticated Laravel encryption envelope. An
    // older export contains a single record, newer ones contain paginated data.
    public async function retryDashboard(
        string $url,
        \Hacklar\HttpClient $http,
        \Illuminate\Encryption\Encrypter $crypt,
        \Hacklar\Cipher $cipher,
        (function(string, string, string): Awaitable<void>) $publish,
    ): Awaitable<bool> {
        invariant(
            Str\starts_with($url, 'https://'),
            'Expected HTTPS dashboard URL',
        );
        $origin = Str\split(Str\slice($url, 8), '/', 2)[0];
        $seen = keyset[];
        $retried = false;
        while ($url !== '') {
            invariant(
                Str\starts_with($url, 'https://'.$origin.'/') &&
                    !\HH\Lib\C\contains($seen, $url),
                'Invalid dashboard pagination',
            );
            $seen[] = $url;
            $reply = await $http->request(
                'GET',
                $url,
                dict[
                    'Cloud-Payload-Version' => '1',
                    'Cloud-Encryption-Cipher' => Str\uppercase($cipher),
                ],
                null,
            );
            invariant(
                $reply['status'] === 200,
                'Dashboard refused failed-job export',
            );
            $page = self::object($crypt->decryptString($reply['body']));
            $records = ($page['data'] ?? vec[$page]) as vec<_>;
            foreach ($records as $record) {
                $row = $record as dict<_, _>;
                invariant(
                    ($row['queue'] ?? null) === $this->queue,
                    'Failed job belongs to another queue',
                );
                $recordId = ($row['id'] ?? null) as arraykey;
                $stored = self::object(($row['payload'] ?? null) as string);
                $id = ($stored['id'] ?? null) as string;
                invariant(
                    \HH\Lib\Regex\matches($id, re'/^[a-f0-9]{48}$/D'),
                    'Invalid failed job ID',
                );
                await $publish(
                    $id,
                    ($stored['name'] ?? null) as string,
                    \base64_decode(($stored['payload'] ?? null) as string, true)
                        as string,
                );
                $this->send(
                    dict[
                        '_cloud_event' => 'failed_job',
                        'id' => (string)$recordId,
                        'queue' => $this->queue,
                        'retried_at' =>
                            self::timestamp((float)\microtime(true)),
                    ],
                    false,
                );
                $retried = true;
            }
            $links = ($page['links'] ?? dict[]) as dict<_, _>;
            $url = ($links['next'] ?? '') as string;
        }
        return $retried;
    }

    private static function timestamp(float $time): string {
        return \gmdate('Y-m-d H:i:s', (int)$time).
            Str\format('.%06d', (int)(($time - (int)$time) * 1000000));
    }

    private function send(dict<string, mixed> $event, bool $required): void {
        try {
            \Hacklar\LineSocket::send(
                $this->events,
                \json_encode($event) as string,
            );
        } catch (\Throwable $e) {
            if ($required) throw $e;
        }
    }
}
