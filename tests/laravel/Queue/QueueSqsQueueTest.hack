namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{SqsQueue, WorkerEvent};
use type Illuminate\Queue\Events\{JobQueued, JobQueueing};
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\{FakeHttpClient, SentRequest};

/**
 * Port of laravel/framework tests/Queue/QueueSqsQueueTest.php.
 *
 * The queue talks to SQS's JSON protocol through a Hacklar\HttpClient, so
 * the cases answer with a FakeHttpClient and read the requests it saw,
 * where Laravel mocks the AWS SqsClient. Hack-forced differences:
 *  - A job is a registered job name and its payload string; pushRaw
 *    unwraps Laravel's payload JSON, so the message body is the queue's
 *    own delivery envelope (id, name, base64 payload) and push returns the
 *    payload uuid, not the SQS message ID.
 *  - The queue is opened for one queue URL or name, with no prefix or
 *    suffix configuration: getQueue() returns a URL as given and adds a
 *    suffix with suffixQueue() only when asked.
 *  - JobQueueing and JobQueued go to the dispatcher setEventDispatcher()
 *    gives.
 *
 *  - A job object's message group and deduplicator travel in the bus
 *    envelope (Hacklar\QueuedCommand), whose onGroup() group and
 *    withDeduplicator() result the FIFO options use.
 *
 * Left out: the job-object deduplicationId() method cases (a bus command
 * has no such method; without a deduplicator a FIFO queue uses the
 * configured group and a random deduplication ID), the cases that delay on a FIFO queue or past
 * 15 minutes (they wait in the database outbox, which tests/sqs.hack
 * covers), the overflow cache store-name and flush-on-clear cases (the
 * overflow cache is one Repository), the after-commit and unique rollback
 * bulk cases, the Delay attribute bulk case and the enum queue name case.
 *
 * By name:
 * - pendingSize(), delayedSize() and reservedSize() read one
 *   GetQueueAttributes reply, checked together in
 *   testSizeProperlyReadsSqsQueueSize:
 *   testPendingSizeProperlyReadsSqsQueuePendingSize,
 *   testDelayedSizeProperlyReadsSqsQueueDelayedSize,
 *   testReservedSizeProperlyReadsSqsQueueReservedSize.
 * - Queue prefix and suffix configuration (the queue is opened for one URL):
 *   testGetQueueProperlyResolvesUrlWithPrefix,
 *   testGetQueueProperlyResolvesFifoUrlWithPrefix,
 *   testGetQueueProperlyResolvesUrlWithSuffix,
 *   testGetQueueProperlyResolvesFifoUrlWithSuffix.
 * - Job objects, PendingDispatch, queue forwarding and the job's
 *   messageGroup/deduplicationId methods and properties (a job is a
 *   registered name and payload; FIFO options come from the bus envelope):
 *   testForwardedQueueNameIsUsedWhenPushing,
 *   testPendingDispatchProperlyPushesJobObjectOntoSqs,
 *   testPushProperlyPushesJobObjectOntoSqsFairQueue,
 *   testPendingDispatchProperlyPushesJobObjectOntoSqsFairQueue,
 *   testPushProperlyPushesJobObjectWithoutMessageGroupOntoSqsFifoQueue,
 *   testPushProperlyPushesJobObjectWithEmptyMessageGroupOntoSqsFifoQueue,
 *   testPushProperlyPushesJobObjectOntoSqsFifoQueueWithMessageGroupMethod,
 *   testPushProperlyPushesJobObjectOntoSqsFifoQueueWithMessageGroupPropertyOverridingMethod,
 *   testPushProperlyPushesJobObjectOntoSqsFifoQueueWithDeduplicationId,
 *   testPendingDispatchProperlyPushesJobObjectOntoSqsFifoQueue,
 *   testPendingDispatchProperlyPushesJobObjectOntoSqsFifoQueueWithDeduplicationId,
 *   testPendingDispatchProperlyPushesJobObjectOntoSqsFifoQueueWithDeduplicator,
 *   testJobObjectCanBeSerializedOntoSqsFifoQueueWithDeduplicator.
 * - Delays on a FIFO queue (they wait in the database outbox, covered by
 *   tests/sqs.hack): testDelayedPushProperlyPushesJobStringOntoSqsFifoQueueWithoutDelay,
 *   testDelayedPushProperlyPushesJobObjectOntoSqsFifoQueueWithoutDelay,
 *   testDelayedPendingDispatchProperlyPushesJobObjectOntoSqsFifoQueueWithoutDelay,
 *   testBulkHonoursPerJobDelay, testBulkHonoursDelayAttribute.
 * - The overflow cache's store name, always/enabled switches, flush on
 *   clear and pop-time storage options (the overflow cache is one
 *   Repository, used past the size threshold):
 *   testPushRawStoresPayloadToCacheWhenExceedingThreshold,
 *   testPushRawAlwaysStoresToCacheWhenAlwaysIsTrue,
 *   testPushRawDoesNotStoreToCacheWhenNotEnabled,
 *   testClearFlushesOverflowStoreWhenFlushOnClearEnabled,
 *   testClearDoesNotFlushOverflowStoreWhenFlushOnClearDisabled,
 *   testClearDoesNotFlushOverflowStoreWhenOverflowDisabled,
 *   testClearForwardsConfiguredStoreNameToFactory,
 *   testBulkComputesQueueableOptionsBeforeApplyingOverflow,
 *   testPopPassesOverflowStorageOptionsToJob.
 * - Bulk cases over enum queue names, FIFO batch sequencing by queue name,
 *   after-commit and unique rollback callbacks, and partial chunk failure
 *   events (bulk sends one queue's raw payloads in SendMessageBatch
 *   chunks): testBulkNormalizesEnumQueueNameInEvents,
 *   testBulkSendsFifoBatchesSequentiallyUsingTheQueueNameForMessageGroups,
 *   testBulkStopsSendingFifoBatchesAfterAFailedRequest,
 *   testBulkDefersAfterCommitJobsUntilTheTransactionCommits,
 *   testBulkRegistersRollbackCallbacksForUniqueAfterCommitJobs,
 *   testBulkFiresQueuedEventsForSuccessfulChunksWhenAnotherChunkFails,
 *   testBulkRethrowsTheOriginalExceptionWhenASingleBatchRequestFails.
 */
// Exposes SqsQueue's protected suffix and overflow helpers.
final class SqsQueueTestQueue extends SqsQueue {
    public function suffixQueuePublic(
        string $queue,
        string $suffix = '',
    ): string {
        return $this->suffixQueue($queue, $suffix);
    }

    public function willOverflowPublic(string $payload): bool {
        return $this->willOverflow($payload);
    }
}

final class QueueSqsQueueTest extends TestCase {
    const string URL = 'https://sqs.example/123456789/emails';

    private static async function queue(
        FakeHttpClient $http,
        string $url = self::URL,
    ): Awaitable<SqsQueueTestQueue> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        return new SqsQueueTestQueue(
            $db,
            $http,
            'https://sqs.example',
            $url,
            60,
            'group',
            null,
        );
    }

    private static function ok(
        dict<string, mixed> $body = dict[],
    ): FakeHttpClient {
        return new FakeHttpClient(
            $_ ==>
                shape('status' => 200, 'body' => \json_encode($body) as string),
        );
    }

    private static function body(SentRequest $request): dict<arraykey, mixed> {
        return self::decode($request['body'] as string);
    }

    private static function decode(string $json): dict<arraykey, mixed> {
        $decoded = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? $decoded : dict[];
    }

    private static function target(SentRequest $request): string {
        return $request['headers']['X-Amz-Target'] ?? '';
    }

    public async function testPopProperlyPopsJobOffOfSqs(): Awaitable<void> {
        $id = Str\repeat('ab', 24);
        $http = new FakeHttpClient(
            $_ ==> shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'Messages' => vec[dict[
                        'Body' => \json_encode(dict[
                            'id' => $id,
                            'name' => 'job',
                            'payload' => \base64_encode('data'),
                        ]),
                        'ReceiptHandle' => 'handle',
                        'Attributes' => dict['ApproximateReceiveCount' => '1'],
                    ]],
                ]) as string,
            ),
        );
        $queue = await self::queue($http);

        $job = await $queue->pop();

        self::assertTrue($job is \Illuminate\Queue\Jobs\SqsJob);
        self::assertSame('data', $job?->getRawBody());
        self::assertSame(
            'AmazonSQS.ReceiveMessage',
            self::target($http->sent()[0]),
        );
    }

    public async function testPopProperlyHandlesEmptyMessage(
    ): Awaitable<void> {
        $queue = await self::queue(self::ok(dict['Messages' => vec[]]));
        self::assertNull(await $queue->pop());
    }

    public async function testDelayedPushProperlyPushesJobOntoSqs(
    ): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http);

        $id = await $queue->later(5, 'job', 'data');

        $request = $http->sent()[0];
        self::assertSame('AmazonSQS.SendMessage', self::target($request));
        $body = self::body($request);
        self::assertSame(self::URL, ($body['QueueUrl'] ?? null));
        self::assertSame(5, ($body['DelaySeconds'] ?? null));
        $message = self::decode(($body['MessageBody'] ?? null) as string);
        self::assertSame($id, ($message['id'] ?? null));
        self::assertSame('job', ($message['name'] ?? null));
        self::assertSame(\base64_encode('data'), ($message['payload'] ?? null));
    }

    public async function testDelayedPushWithDateTimeProperlyPushesJobOntoSqs(
    ): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http);

        await $queue->later(
            (new \DateTimeImmutable())->setTimestamp(\time() + 5),
            'job',
            'data',
        );

        $delay = (self::body($http->sent()[0])['DelaySeconds'] ?? null) as int;
        self::assertGreaterThanOrEqual(4, $delay);
        self::assertLessThanOrEqual(5, $delay);
    }

    public async function testPushProperlyPushesJobOntoSqs(): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http);

        $id = await $queue->push('job', 'data');

        $body = self::body($http->sent()[0]);
        self::assertSame(0, ($body['DelaySeconds'] ?? null));
        $message = self::decode(($body['MessageBody'] ?? null) as string);
        self::assertSame($id, ($message['id'] ?? null));
    }

    public async function testSizeProperlyReadsSqsQueueSize(): Awaitable<void> {
        $queue = await self::queue(self::ok(dict[
            'Attributes' => dict[
                'ApproximateNumberOfMessages' => '1',
                'ApproximateNumberOfMessagesDelayed' => '2',
                'ApproximateNumberOfMessagesNotVisible' => '3',
            ],
        ]));
        self::assertSame(6, await $queue->size());
        self::assertSame(1, await $queue->pendingSize());
        self::assertSame(2, await $queue->delayedSize());
        self::assertSame(3, await $queue->reservedSize());
    }

    public async function testGetQueueProperlyResolvesUrlWithoutPrefix(
    ): Awaitable<void> {
        $queue = await self::queue(self::ok());
        self::assertSame(self::URL, $queue->getQueue(null));
        $url = 'https://sqs.example/123456789/test';
        self::assertSame($url, $queue->getQueue($url));
    }

    public async function testGetQueueProperlyResolvesFifoUrlWithoutPrefix(
    ): Awaitable<void> {
        $queue = await self::queue(self::ok(), self::URL.'.fifo');
        self::assertSame(self::URL.'.fifo', $queue->getQueue(null));
        self::assertSame('test.fifo', $queue->getQueue('test.fifo'));
    }

    public async function testGetQueueEnsuresTheQueueIsOnlySuffixedOnce(
    ): Awaitable<void> {
        $queue = await self::queue(self::ok());
        self::assertSame(
            'test-staging',
            $queue->suffixQueuePublic('test-staging', '-staging'),
        );
        self::assertSame(
            'test-staging',
            $queue->suffixQueuePublic('test', '-staging'),
        );
    }

    public async function testGetFifoQueueEnsuresTheQueueIsOnlySuffixedOnce(
    ): Awaitable<void> {
        $queue = await self::queue(self::ok());
        self::assertSame(
            'test-staging.fifo',
            $queue->suffixQueuePublic('test-staging.fifo', '-staging'),
        );
        self::assertSame(
            'test-staging.fifo',
            $queue->suffixQueuePublic('test.fifo', '-staging'),
        );
    }

    public async function testPushProperlyPushesJobStringOntoSqsFifoQueue(
    ): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http, self::URL.'.fifo');

        await $queue->push('job', 'data');

        $body = self::body($http->sent()[0]);
        self::assertSame('group', ($body['MessageGroupId'] ?? null));
        self::assertNotNull($body['MessageDeduplicationId'] ?? null);
        self::assertFalse(C\contains_key($body, 'DelaySeconds'));
        self::assertSame(
            dict['MessageGroupId' => 'group'],
            Dict\filter_keys(
                $queue->getQueueableOptions('job', 'x.fifo', '', 0),
                $key ==> $key === 'MessageGroupId',
            ),
        );
    }

    public async function testPushProperlyPushesJobObjectOntoSqsFifoQueueWithDeduplicator(
    ): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http, self::URL.'.fifo');
        $job = (
            new \Hacklar\QueuedCommand(
                shape('name' => 'job', 'payload' => 'data'),
                null,
                self::URL.'.fifo',
            )
        )
            ->onGroup('mocked-group');
        $job->withDeduplicator(
            ($payload, $queue) ==>
                $queue === self::URL.'.fifo' && $payload === 'data'
                    ? 'mocked-id'
                    : 'unexpected',
        );
        $entry = $job->toQueueEntry();

        await $queue->push($entry['name'], $entry['payload']);

        $body = self::body($http->sent()[0]);
        self::assertSame('mocked-group', ($body['MessageGroupId'] ?? null));
        self::assertSame('mocked-id', (
            $body['MessageDeduplicationId'] ?? null
        ));
    }

    public async function testBulkSendsAllJobsInASingleBatchRequest(
    ): Awaitable<void> {
        $http = self::batchOk();
        $queue = await self::queue($http);

        await $queue->bulk(vec['a', 'b', 'c'], 'data');

        self::assertCount(1, $http->sent());
        $request = $http->sent()[0];
        self::assertSame('AmazonSQS.SendMessageBatch', self::target($request));
        $body = self::body($request);
        self::assertSame(self::URL, ($body['QueueUrl'] ?? null));
        self::assertSame(vec['a', 'b', 'c'], self::batchNames($body));
    }

    public async function testBulkChunksAtTenMessagesPerBatch(
    ): Awaitable<void> {
        $http = self::batchOk();
        $queue = await self::queue($http);
        $jobs = vec[];
        for ($i = 1; $i <= 15; $i++)
            $jobs[] = 'job.'.$i;

        await $queue->bulk($jobs, 'data');

        self::assertSame(
            vec[10, 5],
            Vec\map(
                $http->sent(),
                $request ==> C\count(
                    (self::body($request)['Entries'] ?? null) as vec<_>,
                ),
            ),
        );
    }

    public async function testBulkChunksWhenCumulativePayloadSizeExceedsLimit(
    ): Awaitable<void> {
        $http = self::batchOk();
        $queue = await self::queue($http);

        await $queue->bulk(vec['a', 'b', 'c'], Str\repeat('x', 300000));

        self::assertSame(
            vec[2, 1],
            Vec\map(
                $http->sent(),
                $request ==> C\count(
                    (self::body($request)['Entries'] ?? null) as vec<_>,
                ),
            ),
        );
    }

    public async function testBulkRaisesQueueingAndQueuedEventsForEachJob(
    ): Awaitable<void> {
        $queue = await self::queue(self::batchOk());
        $events = new Dispatcher<WorkerEvent>();
        $dispatched = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $dispatched->value[] = $event;
        });
        $queue->setEventDispatcher($events);

        await $queue->bulk(vec['a', 'b'], 'data');

        self::assertSame(
            vec['queueing', 'queueing', 'queued', 'queued'],
            Vec\map(
                $dispatched->value,
                $event ==> $event is JobQueueing
                    ? 'queueing'
                    : ($event is JobQueued ? 'queued' : 'other'),
            ),
        );
    }

    public async function testBulkThrowsWhenSqsReportsFailedEntries(
    ): Awaitable<void> {
        $http = new FakeHttpClient($request ==> {
            $entries = (self::body($request)['Entries'] ?? null) as vec<_>;
            $first = $entries[0] as dict<_, _>;
            return shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'Successful' => vec[],
                    'Failed' => vec[
                        dict['Id' => ($first['Id'] ?? null), 'Code' => 'X'],
                    ],
                ]) as string,
            );
        });
        $queue = await self::queue($http);

        await self::assertThrowsAsync(
            \Hacklar\QueueBatchFailure::class,
            () ==> $queue->bulk(vec['a'], 'data'),
        );
    }

    public async function testBulkDoesNothingWithEmptyInput(): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http);

        await $queue->bulk(vec[], 'data');

        self::assertSame(vec[], $http->sent());
    }

    public async function testPushRawDoesNotStoreToCacheWhenBelowThreshold(
    ): Awaitable<void> {
        $http = self::ok();
        $queue = await self::queue($http);
        self::assertFalse($queue->willOverflowPublic('small'));
        self::assertTrue($queue->willOverflowPublic(Str\repeat('x', 1048577)));

        await $queue->pushRaw(
            \json_encode(dict['job' => 'job', 'data' => 'data']) as string,
        );

        $message = self::decode(
            (self::body($http->sent()[0])['MessageBody'] ?? null) as string,
        );
        self::assertSame(\base64_encode('data'), ($message['payload'] ?? null));
    }

    private static function batchOk(): FakeHttpClient {
        return new FakeHttpClient(
            $request ==> shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'Successful' => Vec\map(
                        (self::body($request)['Entries'] ?? null) as vec<_>,
                        $entry ==> dict[
                            'Id' => (($entry as dict<_, _>)['Id'] ?? null),
                        ],
                    ),
                    'Failed' => vec[],
                ]) as string,
            ),
        );
    }

    private static function batchNames(
        dict<arraykey, mixed> $body,
    ): vec<string> {
        return Vec\map(
            ($body['Entries'] ?? null) as vec<_>,
            $entry ==> (
                self::decode(
                    (($entry as dict<_, _>)['MessageBody'] ?? null) as string,
                )['name'] ??
                null
            ) as string,
        );
    }
}

<<__EntryPoint>>
async function laravel_queue_sqs_queue_test(): Awaitable<void> {
    await (new QueueSqsQueueTest())->run();
}
