namespace Illuminate\Queue;

use namespace HH\Lib\{C, Math, SecureRandom, Str, Vec};
use type Hacklar\{FailedJob, FailedJobData, Sql, Value};

/**
 * Laravel's SQS queue, opened for one queue URL (or a queue name that
 * GetQueueUrl resolves). Requests go through Hacklar\HttpClient where
 * Laravel holds an AWS SqsClient, so getSqs() returns that client. Delays
 * past SQS's 15 minutes, and any delay on a FIFO queue, wait in the
 * lara_sqs_jobs outbox; payloads too large for a message overflow into the
 * cache. getQueue() resolves a name or URL as Laravel does, but without a
 * prefix: a name is resolved with GetQueueUrl. suffixQueue and
 * willOverflow are public where Laravel's are protected, since Laravel's
 * tests reach them through the queue's configuration.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Not final, as in Laravel; tests extend it to reach its protected helpers. */
class SqsQueue extends \Illuminate\Queue\Queue {
    private string $scope;
    private ?string $resolvedUrl = null;
    public function __construct(
        private \Illuminate\Database\Connection $db,
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        private string $queueUrl,
        private int $visibility,
        private string $group,
        private ?\Illuminate\Cache\Repository $overflow,
        private ?\Hacklar\CloudQueue $cloud = null,
        private bool $alwaysOverflow = false,
        private bool $shortPoll = false,
    ) {
        invariant(
            $queueUrl !== '' && $visibility > 0 && $visibility <= 43200,
            'Invalid SQS configuration',
        );
        $this->scope = \hash(
            'sha256',
            Str\contains($queueUrl, '://')
                ? $queueUrl
                : $endpoint.'/'.$queueUrl,
        ) as string;
    }
    public function outbox(): \Hacklar\QueueOutbox {
        return new \Hacklar\QueueOutbox('lara_sqs_jobs', $this->scope);
    }

    // Create the job object for a delivery this queue claimed.
    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $reserved,
        string $name,
        string $queue,
        string $connection,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
    ): Jobs\Job {
        return new Jobs\SqsJob(
            $reserved['id'],
            $name,
            $queue,
            $reserved['attempts'] ?? 1,
            $connection,
            null,
            $command,
            $policy,
            $reserved['payload'],
            $this,
            $reserved,
        );
    }

    private static function object(string $json): dict<arraykey, mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
    private async function call(
        string $action,
        dict<string, mixed> $params,
    ): Awaitable<dict<arraykey, mixed>> {
        if ($this->resolvedUrl is null) {
            if (Str\contains($this->queueUrl, '://'))
                $this->resolvedUrl = $this->queueUrl;
            else {
                $found = await $this->sqsRequest(
                    'GetQueueUrl',
                    dict['QueueName' => $this->queueUrl],
                );
                $this->resolvedUrl = ($found['QueueUrl'] ?? null) as string;
            }
        }
        $params['QueueUrl'] = $this->resolvedUrl;
        return await $this->sqsRequest($action, $params);
    }

    private async function sqsRequest(
        string $action,
        dict<string, mixed> $params,
    ): Awaitable<dict<arraykey, mixed>> {
        $reply = await $this->http->request(
            'POST',
            $this->endpoint.'/',
            dict[
                'Content-Type' => 'application/x-amz-json-1.0',
                'X-Amz-Target' => 'AmazonSQS.'.$action,
            ],
            \json_encode($params) as string,
        );
        if ($reply['status'] !== 200)
            throw new \RuntimeException(
                'SQS '.$action.' returned HTTP '.(string)$reply['status'],
            );
        return $reply['body'] === '' ? dict[] : self::object($reply['body']);
    }
    private function objectKey(string $id): string {
        return 'sqs-'.$this->scope.'-'.$id;
    }
    public function publish(
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void> {
        return $this->publishMessage(
            shape(
                'id' => $id,
                'name' => $name,
                'payload' => $payload,
                'at' => $at,
            ),
        );
    }

    <<__Override>>
    public async function publishMessage(
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        $params = await $this->prepare($message);
        if ($params is null) return;
        await $this->call('SendMessage', $params);
        $this->cloud?->event('queued');
    }

    <<__Override>>
    public async function publishMany(
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<void> {
        list($entries, $accepted) =
            await $this->prepareBatchMessages($messages);
        foreach ($this->chunkBatchEntries($entries) as $chunk)
            $accepted = await $this->sendBatchedMessages($chunk, $accepted);
    }

    // Prepare the batch entries of the given messages. A message the
    // outbox holds back is accepted at once and gets no entry.
    protected async function prepareBatchMessages(
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<(vec<dict<string, mixed>>, vec<string>)> {
        $entries = vec[];
        $accepted = vec[];
        foreach ($messages as $message) {
            $params = await $this->prepare($message);
            if ($params is null) $accepted[] = $message['id'];
            else
                $entries[] = $this->prepareSendMessageBatchEntry(
                    $message['id'],
                    $params,
                );
        }
        return tuple($entries, $accepted);
    }

    // Prepare a single SendMessageBatch entry.
    protected function prepareSendMessageBatchEntry(
        string $id,
        dict<string, mixed> $message,
    ): dict<string, mixed> {
        $message['Id'] = $id;
        return $message;
    }

    // Chunk batch entries by SQS's limits: ten messages and 1 MiB of
    // message bodies per request.
    protected function chunkBatchEntries(
        vec<dict<string, mixed>> $entries,
    ): vec<vec<dict<string, mixed>>> {
        $chunks = vec[];
        $chunk = vec[];
        $bytes = 0;
        foreach ($entries as $entry) {
            $length = Str\length(($entry['MessageBody'] ?? '') as string);
            if (
                C\count($chunk) === 10 ||
                ($chunk !== vec[] && $bytes + $length > 1048576)
            ) {
                $chunks[] = $chunk;
                $chunk = vec[];
                $bytes = 0;
            }
            $chunk[] = $entry;
            $bytes += $length;
        }
        if ($chunk !== vec[]) $chunks[] = $chunk;
        return $chunks;
    }

    // Send the batched messages to SQS: the IDs accepted so far, with this
    // batch's. A batch SQS partly refuses throws QueueBatchFailure.
    protected function sendBatchedMessages(
        vec<dict<string, mixed>> $entries,
        vec<string> $accepted,
    ): Awaitable<vec<string>> {
        return $this->sendBatch($entries, $accepted);
    }

    // Determine if the given payload is over SQS's message size, or every
    // payload overflows.
    protected function willOverflow(string $payload): bool {
        return $this->alwaysOverflow || Str\length($payload) > 1048576;
    }

    // Store the message body's payload in the overflow cache and return
    // the body that points at it.
    protected async function overflow(
        string $id,
        dict<string, mixed> $body,
    ): Awaitable<string> {
        $cache = $this->overflow;
        if ($cache is null)
            throw new \LengthException('Job exceeds SQS message size');
        await $cache->put(
            $this->objectKey($id),
            ($body['payload'] ?? '') as string,
            15 * 86400,
        );
        unset($body['payload']);
        $body['overflow'] = '1';
        return \json_encode($body) as string;
    }

    // Get the SendMessage options of a job: a FIFO queue's message group
    // and deduplication ID, or another queue's delay. Laravel reads the
    // group and deduplicator from the job object; here they come from the
    // bus envelope ($command: its onGroup() group and withDeduplicator()
    // result), with the configured group and a random ID as defaults.
    public function getQueueableOptions(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $job,
        string $queue,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $payload,
        int $delay = 0,
        ?\Hacklar\QueuedCommand $command = null,
    ): dict<string, mixed> {
        if (Str\ends_with($queue, '.fifo'))
            return dict[
                'MessageGroupId' => $command?->messageGroup ?? $this->group,
                'MessageDeduplicationId' => $command?->deduplicationId() ??
                    (\bin2hex(SecureRandom\string(24)) as string),
            ];
        return dict['DelaySeconds' => $delay];
    }

    // Get the queue URL, or the queue name GetQueueUrl resolves: the
    // configured queue, or the given name or URL.
    public function getQueue(?string $queue = null): string {
        $queue ??= $this->queueUrl;
        return
            Str\contains($queue, '://') ? $queue : $this->suffixQueue($queue);
    }

    // Add the given suffix to the queue name, before a FIFO queue's .fifo.
    protected function suffixQueue(string $queue, string $suffix = ''): string {
        if (Str\ends_with($queue, '.fifo')) {
            $queue = Str\strip_suffix($queue, '.fifo');
            return Str\strip_suffix($queue, $suffix).$suffix.'.fifo';
        }
        return Str\strip_suffix($queue, $suffix).$suffix;
    }

    // Get the underlying SQS client: the HTTP client requests go through.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSqs(): \Hacklar\HttpClient {
        return $this->http;
    }

    private async function sendBatch(
        vec<dict<string, mixed>> $entries,
        vec<string> $accepted,
    ): Awaitable<vec<string>> {
        $reply =
            await $this->call('SendMessageBatch', dict['Entries' => $entries]);
        $confirmed = keyset[];
        foreach ((($reply['Successful'] ?? vec[]) as vec<_>) as $result) {
            $row = $result as dict<_, _>;
            $confirmed[] = ($row['Id'] ?? null) as string;
        }
        $failed = vec[];
        foreach ($entries as $entry) {
            $id = ($entry['Id'] ?? null) as string;
            if (C\contains($confirmed, $id)) {
                $accepted[] = $id;
                $this->cloud?->event('queued');
            } else $failed[] = $id;
        }
        if ($failed !== vec[])
            throw new \Hacklar\QueueBatchFailure($accepted, $failed);
        return $accepted;
    }

    private async function prepare(
        \Hacklar\QueueMessage $message,
    ): Awaitable<?dict<string, mixed>> {
        $id = $message['id'];
        $name = $message['name'];
        $payload = $message['payload'];
        $at = $message['at'];
        $delay = Math\maxva(0, $at - \time());
        $fifo = Str\ends_with($this->queueUrl, '.fifo');
        if ($delay > 900 || ($fifo && $delay > 0)) {
            await $this->outbox()->putMany($this->db, vec[$message]);
            return null;
        }
        $body = dict[
            'id' => $id,
            'name' => $name,
            'payload' => \base64_encode($payload),
            'queued_at' => $message['queued_at'] ?? \time(),
            'offset_attempts' => $message['offset'] ?? 0,
        ];
        $encoded = \json_encode($body) as string;
        if ($this->willOverflow($encoded))
            $encoded = await $this->overflow($id, $body);
        $params = dict['MessageBody' => $encoded];
        foreach (
            $this->getQueueableOptions(
                $name,
                $this->queueUrl,
                $encoded,
                $delay,
                $name === \Hacklar\QueuedCommand::JOB
                    ? \Hacklar\QueuedCommand::unserialize($payload)
                    : null,
            ) as $key => $value
        )
            $params[$key] = $value;
        return $params;
    }
    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        $cloud = $this->cloud;
        if ($cloud is nonnull && $cloud->usesAgent()) {
            $message = await $cloud->receive();
            if ($message is null) return null;
        } else {
            $params = dict[
                'MaxNumberOfMessages' => 1,
                'VisibilityTimeout' => $this->visibility,
                'AttributeNames' =>
                    vec['ApproximateReceiveCount', 'SentTimestamp'],
            ];
            if ($this->shortPoll) $params['WaitTimeSeconds'] = 0;
            $result = await $this->call('ReceiveMessage', $params);
            $messages = ($result['Messages'] ?? vec[]) as vec<_>;
            if (!isset($messages[0])) return null;
            $message = $messages[0] as dict<_, _>;
        }
        $body = self::object(($message['Body'] ?? null) as string);
        $id = ($body['id'] ?? null) as string;
        invariant(
            \HH\Lib\Regex\matches($id, re'/^[a-f0-9]{48}$/D'),
            'Invalid SQS job ID',
        );
        if (($body['overflow'] ?? '') === '1') {
            $cache = $this->overflow;
            invariant($cache is nonnull, 'Missing SQS overflow cache');
            $stored = await $cache->get($this->objectKey($id));
            invariant($stored is string, 'Missing overflow payload');
            $payload = \base64_decode($stored, true) as string;
        } else
            $payload = \base64_decode(
                ($body['payload'] ?? null) as string,
                true,
            ) as string;
        $attrs = ($message['Attributes'] ?? null) as dict<_, _>;
        $job = shape(
            'id' => $id,
            'name' => ($body['name'] ?? null) as string,
            'payload' => $payload,
            'token' => ($message['ReceiptHandle'] ?? null) as string,
            'attempts' => \Hacklar\Value::integer(
                $attrs['ApproximateReceiveCount'] ?? null,
            ) +
                \Hacklar\Value::integer($body['offset_attempts'] ?? 0),
            'queued_at' => \Hacklar\Value::integer(
                $body['queued_at'] ??
                    Math\int_div(
                        \Hacklar\Value::integer(
                            $attrs['SentTimestamp'] ?? (\time() * 1000),
                        ),
                        1000,
                    ),
            ),
        );
        if ($cloud is nonnull) {
            $job['started'] = (float)\microtime(true);
            if ($cloud->usesAgent())
                $job['agent_id'] = ($message['MessageId'] ?? null) as string;
            $cloud->event('started');
        }
        return $job;
    }
    public async function finish(
        \Hacklar\QueueJob $job,
        ?int $resumeAt,
    ): Awaitable<void> {
        if ($resumeAt is nonnull)
            await $this->publish(
                $job['id'],
                $job['name'],
                $job['payload'],
                $resumeAt,
            );
        await $this->ack($job);
        $this->cloud
            ?->event($resumeAt is null ? 'processed' : 'released', $job);
    }

    <<__Override>>
    public function retryAfter(): int {
        return $this->visibility;
    }

    <<__Override>>
    public async function hold(
        \Hacklar\QueueJob $job,
        int $seconds,
    ): Awaitable<void> {
        await $this->call('ChangeMessageVisibility', dict[
            'ReceiptHandle' => $job['token'],
            'VisibilityTimeout' => Math\minva(43200, $seconds),
        ]);
    }

    <<__Override>>
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        $delay = Math\maxva(0, $at - \time());
        $cloud = $this->cloud;
        if ($delay < 43200) {
            if ($cloud is nonnull && $cloud->usesAgent())
                await $cloud->result($job, $delay);
            else await $this->hold($job, $delay);
        } else {
            await $this->publishMessage(shape(
                'id' => $job['id'],
                'name' => $job['name'],
                'payload' => $job['payload'],
                'at' => $at,
                'queued_at' => $job['queued_at'] ?? \time(),
                'offset' => $job['attempts'] ?? 1,
            ));
            await $this->ack($job);
        }
        $cloud?->event('released', $job);
    }

    private async function ack(\Hacklar\QueueJob $job): Awaitable<void> {
        $cloud = $this->cloud;
        if ($cloud is nonnull && $cloud->usesAgent())
            await $cloud->result($job, null);
        else
            await $this->call(
                'DeleteMessage',
                dict['ReceiptHandle' => $job['token']],
            );
    }
    <<__Override>>
    public async function reject(
        \Hacklar\QueueJob $job,
        ?\Throwable $failure = null,
    ): Awaitable<void> {
        $cloud = $this->cloud;
        if ($cloud is nonnull) {
            $cloud->event('failed', $job, $failure);
            await $this->ack($job);
            return;
        }
        $row = dict[
            'id' => $job['id'],
            'scope' => $this->scope,
            'name' => $job['name'],
            'payload' => \base64_encode($job['payload']),
            'available' => \time(),
            'attempts' => 3,
            'reported_attempts' => $job['attempts'] ?? 1,
        ];
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_sqs_jobs',
            vec[$row],
            dict[
                'attempts' => 3,
                'reported_attempts' => $row['reported_attempts'],
                'available' => $row['available'],
                'payload' => $row['payload'],
            ],
        );
        await $this->call(
            'DeleteMessage',
            dict['ReceiptHandle' => $job['token']],
        );
    }
    <<__Override>>
    // Like Laravel, returns the approximate size counted before the purge.
    public async function clear(): Awaitable<int> {
        $size = await $this->size();
        await $this->call('PurgeQueue', dict[]);
        return $size;
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        $reply = await $this->call('GetQueueAttributes', dict[
            'AttributeNames' => vec[
                'ApproximateNumberOfMessages',
                'ApproximateNumberOfMessagesDelayed',
                'ApproximateNumberOfMessagesNotVisible',
            ],
        ]);
        $values = ($reply['Attributes'] ?? dict[]) as dict<_, _>;
        $failed = await $this->failedCount();
        return shape(
            'ready' => \Hacklar\Value::integer(
                $values['ApproximateNumberOfMessages'] ?? 0,
            ),
            'delayed' => \Hacklar\Value::integer(
                $values['ApproximateNumberOfMessagesDelayed'] ?? 0,
            ),
            'reserved' => \Hacklar\Value::integer(
                $values['ApproximateNumberOfMessagesNotVisible'] ?? 0,
            ),
            'failed' => $failed,
        );
    }

    private function failedQuery(Sql $columns, ?string $id = null): Sql {
        $query = Sql::raw('SELECT ')->then($columns)
            ->then(Sql::raw(
                ' FROM lara_sqs_jobs WHERE attempts >= 3 AND scope = ',
            ))
            ->then(Sql::value($this->scope));
        if ($id is nonnull)
            $query =
                $query->then(Sql::raw(' AND id = '))->then(Sql::value($id));
        return $query;
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        $result = await $this->db->execute(
            $this->failedQuery(
                Sql::raw(
                    'id, name, COALESCE(reported_attempts, attempts) AS attempts',
                ),
            )
                ->then(Sql::raw(' ORDER BY available, id')),
        );
        return $result['rows'];
    }

    <<__Override>>
    public async function failedData(
        ?string $id,
    ): Awaitable<vec<FailedJobData>> {
        $query = $this->failedQuery(
            Sql::raw(
                'id, name, COALESCE(reported_attempts, attempts) AS attempts, payload, available AS failed_at',
            ),
            $id,
        )
            ->then(Sql::raw(' ORDER BY available, id'));
        $rows = (await $this->db->execute($query))['rows'];
        return Vec\map($rows, $row ==> {
            $payload =
                \base64_decode(($row['payload'] ?? null) as string, true);
            $row['payload'] = $payload is string ? $payload : null;
            return FailedJob::data($row);
        });
    }

    <<__Override>>
    public async function failedCount(): Awaitable<int> {
        $row = (
            await $this->db
                ->execute($this->failedQuery(Sql::raw('COUNT(*) AS total')))
        )['rows'][0] ??
            null;
        return Value::integer($row['total'] ?? 0);
    }
    <<__Override>>
    public async function forgetFailed(
        ?string $id,
        int $before,
    ): Awaitable<int> {
        invariant(
            $this->cloud is null,
            'Cloud failures are managed in the dashboard',
        );
        return await \Illuminate\Queue\Queue::removeFailed(
            $this->db,
            'lara_sqs_jobs',
            $id,
            $before,
            \Hacklar\Sql::compare(
                'scope',
                \Hacklar\Comparison::EQ,
                $this->scope,
            ),
            \Hacklar\Sql::raw('attempts >= 3 AND available <= '),
        );
    }
    public async function retry(string $id): Awaitable<bool> {
        $cloud = $this->cloud;
        if ($cloud is nonnull && Str\starts_with($id, 'https://'))
            return await $cloud->retryDashboard(
                $id,
                new \Hacklar\CurlClient(),
                \Hacklar\EncryptionConfig::configured(),
                \Hacklar\EncryptionConfig::configuredCipher(),
                ($job, $name, $data) ==> $this->publish($job, $name, $data, 0),
            );
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'UPDATE lara_sqs_jobs SET attempts = 0, reported_attempts = NULL, offset_attempts = 0, available = 0, queued_at = ',
            )->then(\Hacklar\Sql::value(\time()))
                ->then(\Hacklar\Sql::raw(' WHERE attempts >= 3 AND scope = '))
                ->then(\Hacklar\Sql::value($this->scope))
                ->then(\Hacklar\Sql::raw(' AND id = '))
                ->then(\Hacklar\Sql::value($id)),
        );
        return $result['affected'] === 1;
    }
}
