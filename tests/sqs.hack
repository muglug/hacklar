namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use namespace Hacklar;

<<__EntryPoint>>
async function sqs_tests(): Awaitable<void> {
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $jobs = \App\queueConnections()->open($db, 'sqs');
        $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
        $fail = new \HH\Lib\Ref(true);
        $jobs->register('test', async $payload ==> {
            if ($payload === 'fail' && $fail->value)
                throw new \DomainException('test failure');
            $seen->value[] = $payload;
        });
        $large = Str\repeat("\x00\xff", 450000);
        await $db->transaction($tx ==> $jobs->enqueue($tx, 'test', $large, 0));
        invariant(await $jobs->workOne(), 'Deliver overflow from outbox');
        invariant(
            $seen->value === vec[$large],
            'Oversized binary payload preserved',
        );
        await $jobs->push('test', 'delayed', 3600);
        $status = await $jobs->status();
        invariant(
            $status['delayed'] >= 1,
            'Status includes a delayed outbox row',
        );
        invariant(!await $jobs->workOne(), 'Long delay');
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_sqs_jobs SET available = 0'),
        );
        invariant(await $jobs->workOne(), 'Relay due job');
        $id = await $jobs->push('test', 'fail');
        for ($i = 0; $i < 3; $i++) {
            try {
                await $jobs->workOne();
                throw new \LogicException('Expected job failure');
            } catch (\DomainException $_) {
            }
            if ($i < 2) {
                invariant(!await $jobs->workOne(), 'Active visibility timeout');
                await \HH\Asio\usleep(1200000);
            }
        }
        $failed = await $jobs->failed();
        invariant(
            (await $jobs->status())['failed'] === 1,
            'Status includes SQL failure',
        );
        invariant(
            C\count($failed) === 1 && ($failed[0]['id'] ?? null) === $id,
            'Failed job recorded',
        );
        invariant(
            await $jobs->forgetFailed($id, 0) === 0,
            'Retain recent SQS failure',
        );
        invariant(await $jobs->retry($id), 'Retry failed job');
        $fail->value = false;
        invariant(await $jobs->workOne(), 'Process retry');
        invariant(
            C\count($seen->value) === 3 && $seen->value[2] === 'fail',
            'Retry delivery',
        );
        invariant(await $jobs->failed() === vec[], 'Failure cleared');
        if (\App\setting('SQS_QUEUE_URLS', '') !== '') {
            $priority = \App\jobs($db, 'high', 'sqs', true);
            $priority->register('test', async $payload ==> {
                $seen->value[] = $payload;
            });
            await $db->transaction(
                $tx ==> $priority->enqueue($tx, 'test', 'high queue', 0),
            );
            invariant(
                (await $priority->status())['ready'] >= 1,
                'Named queue stages its own job',
            );
            invariant(
                !await $jobs->workOne(),
                'Default SQS worker skips the named outbox',
            );
            invariant(
                await $priority->workOne(),
                'Named SQS worker relays and processes its job',
            );
            invariant(
                C\lastx($seen->value) === 'high queue',
                'Named SQS endpoint delivered its own job',
            );
        }
        $batch = \HH\Lib\Vec\map(
            \HH\Lib\Vec\range(1, 11),
            $i ==> shape('name' => 'test', 'payload' => 'batch '.(string)$i),
        );
        $ids = await $jobs->pushMany($batch);
        invariant(
            C\count(keyset($ids)) === 11,
            'Bulk sends more than one provider batch',
        );
        for ($i = 0; $i < 11; $i++)
            invariant(await $jobs->workOne(), 'Deliver batched job');
        invariant(!await $jobs->workOne(), 'Exactly eleven batched jobs');
        $fake = new Hacklar\Testing\FakeHttpClient($request ==> {
            invariant($request['method'] === 'POST', 'Send batch request');
            return shape(
                'status' => 200,
                'body' =>
                    '{"Successful":[{"Id":"a"}],"Failed":[{"Id":"b","Code":"BadEntry"}]}',
            );
        });
        $batchFailure = new \Illuminate\Queue\SqsQueue(
            $db,
            $fake,
            'https://sqs.example',
            'https://sqs.example/test',
            60,
            'default',
            null,
        );
        try {
            await $batchFailure->publishMany(vec[
                shape(
                    'id' => 'a',
                    'name' => 'test',
                    'payload' => 'accepted',
                    'at' => 0,
                ),
                shape(
                    'id' => 'b',
                    'name' => 'test',
                    'payload' => 'rejected',
                    'at' => 0,
                ),
            ]);
            invariant_violation(
                'A partial HTTP success must surface rejected messages',
            );
        } catch (Hacklar\QueueBatchFailure $partial) {
            invariant(
                $partial->accepted === vec['a'] &&
                    $partial->failed === vec['b'],
                'Identify partial delivery',
            );
        }
        $purgePeer = new Hacklar\Testing\FakeHttpClient($request ==> {
            if (
                ($request['headers']['X-Amz-Target'] ?? '') ===
                    'AmazonSQS.GetQueueAttributes'
            )
                return shape(
                    'status' => 200,
                    'body' =>
                        '{"Attributes":{"ApproximateNumberOfMessages":"3",'.
                        '"ApproximateNumberOfMessagesDelayed":"1",'.
                        '"ApproximateNumberOfMessagesNotVisible":"2"}}',
                );
            invariant(
                ($request['headers']['X-Amz-Target'] ?? '') ===
                    'AmazonSQS.PurgeQueue' &&
                    $request['body'] ===
                        '{"QueueUrl":"https:\\/\\/sqs.example\\/cleared"}',
                'Purge uses the configured physical queue',
            );
            return shape('status' => 200, 'body' => '');
        });
        $purge = new \Illuminate\Queue\SqsQueue(
            $db,
            $purgePeer,
            'https://sqs.example',
            'https://sqs.example/cleared',
            60,
            'default',
            null,
        );
        invariant(
            await $purge->clear() === 6,
            'SQS clear returns the approximate size counted before the purge',
        );
        await retry_delivery_contract($db, $jobs);
        await retry_policy_transport_contract($jobs);
        await durable_chain_failure_contract($db, $jobs);
        await durable_batch_retry_contract($db, $jobs);
        await durable_batch_job_policy_contract($db, $jobs);
        await typed_job_missing_provider_contract($db, $jobs);
        await wake_delivery_contract($db, $jobs);
        echo "SQS delay, visibility, overflow, failure and retry passed\n";
    } finally {
        await $db->close();
    }
}
