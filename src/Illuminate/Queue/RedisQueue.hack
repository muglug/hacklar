namespace Illuminate\Queue;

use type Illuminate\Support\TimeDelay;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
use type Illuminate\Support\Collection;
use type Hacklar\FailedJobData;

/**
 * Laravel's Redis queue. Each queue keeps its jobs in one hash with a
 * sorted set of ready, delayed and reserved jobs scored by when they are
 * due, and one of failed jobs (see LuaScripts); each script atomically
 * updates the job data and the time-ordered indexes. getQueue() and
 * getQueueRedisKey() name the hash slot ({jobs} or {jobs:name}) where
 * Laravel names the queues:name list. Laravel's migrate and
 * migrateExpiredJobs are not needed: delayed jobs share the ready set and
 * pop reserves expired reservations again. getRedis() is the connection,
 * since the queue holds no Redis manager, and the queue lists its queues
 * with KEYS, so a Redis Cluster lists only the queues on the node it asks.
 * getQueueRedisKey, isClusterConnection and allQueueNames are public
 * where Laravel's are protected, since Laravel's tests reach them by
 * reflection.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Not final, as in Laravel; tests extend it to reach its protected helpers. */
class RedisQueue extends \Illuminate\Queue\Queue {
    const string OUTBOX = 'lara_queue_outbox';
    private string $outboxPartition;

    public function outbox(): \Hacklar\QueueOutbox {
        return new \Hacklar\QueueOutbox(
            self::OUTBOX,
            null,
            $this->outboxPartition,
        );
    }

    public function __construct(
        private \Illuminate\Redis\Connections\Connection $redis,
        string $default = 'default',
        string $connection = 'redis',
    ) {
        \Hacklar\JobQueue::validateQueue($default);
        $this->default = $default;
        \Illuminate\Queue\QueueManager::validateName($connection);
        // The default connection retains its original rows. The colon reserves
        // named connection partitions outside the valid queue name space.
        $this->outboxPartition = $connection === 'redis'
            ? $default
            : ':'.(\hash('sha256', $connection.':'.$default) as string);
        $this->connectionName = $connection;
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
        return new Jobs\RedisJob(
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

    public function onConnection(
        string $connection,
    ): \Illuminate\Queue\RedisQueue {
        $queue = new \Illuminate\Queue\RedisQueue(
            $this->redis,
            $this->default,
            $connection,
        );
        return $this->copySettingsTo($queue);
    }

    // Hack-only: this connection opened for another queue.
    <<__Override>>
    public function forQueue(string $queue): RedisQueue {
        if ($queue === $this->default) return $this;
        $other = new RedisQueue($this->redis, $queue, $this->connectionName);
        return $this->copySettingsTo($other);
    }

    private function script(
        string $lua,
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisScalar> {
        $slot = $this->getQueue(null);
        return $this->redis->command(Vec\concat(
            vec[
                'EVAL',
                $lua,
                '3',
                $this->redis->key($slot, 'data'),
                $this->redis->key($slot, 'ready'),
                $this->redis->key($slot, 'failed'),
            ],
            $args,
        ));
    }

    // Push an array of jobs onto the queue on a cluster connection. Every
    // job of a bulk shares the queue's hash slot, so bulk() already pushes
    // them with one script call on a cluster too.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function bulkOnClusterConnection(
        vec<QueuePushable> $jobs,
        string $data = '',
        ?string $queue = null,
    ): Awaitable<void> {
        return $this->bulk($jobs, $data, $queue);
    }

    // Migrate any delayed or expired jobs onto the primary queue. A delayed
    // job waits in the ready set under its available-at score and pop
    // reserves an expired reservation again, so there is nothing to move.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    /* HAKANA_IGNORE[UnnecessaryAsyncAnnotation] Laravel API; nothing to wait for. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API; nothing to wait for. */
    protected async function migrate(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ string $queue): Awaitable<void> {}

    // Migrate the delayed jobs that are ready to the regular queue: none
    // need moving (see migrate), so none are returned.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnnecessaryAsyncAnnotation] Laravel API; nothing to wait for. */
    public async function migrateExpiredJobs(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $from,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $to,
    ): Awaitable<vec<string>> {
        return vec[];
    }

    // Push a raw job onto the queue after (n) seconds.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function laterRaw(
        TimeDelay $delay,
        string $payload,
        ?string $queue = null,
    ): Awaitable<string> {
        return $this->pushRaw(
            $payload,
            $queue,
            dict['delay' => $this->secondsUntil($delay)],
        );
    }

    // Retrieve the next job from the queue: reserve it under a new token.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function retrieveNextJob(
        string $queue,
    ): Awaitable<?\Hacklar\QueueJob> {
        return $this->forQueue($queue)->claim();
    }

    // Delete a reserved job from the queue.
    public function deleteReserved(
        string $queue,
        Jobs\RedisJob $job,
    ): Awaitable<void> {
        return $this->forQueue($queue)->finish($job->getReservedJob(), null);
    }

    // Delete a reserved job from the reserved queue and release it.
    public function deleteAndRelease(
        string $queue,
        Jobs\RedisJob $job,
        int $delay,
    ): Awaitable<void> {
        return $this->forQueue($queue)
            ->postpone($job->getReservedJob(), $this->availableAt($delay));
    }

    // Get a random ID string.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getRandomId(): string {
        return self::newDeliveryId();
    }

    // Get the hash slot of the queue: {jobs} for the default queue name,
    // otherwise {jobs:name}.
    public function getQueue(?string $queue): string {
        $queue = $queue is null ? $this->default : $this->resolveQueue($queue);
        return $queue === 'default' ? '{jobs}' : '{jobs:'.$queue.'}';
    }

    // Get the queue's job hash key, with the connection's prefix.
    protected function getQueueRedisKey(?string $queue = null): string {
        return $this->redis->key($this->getQueue($queue), 'data');
    }

    // Get the connection for the queue.
    public function getConnection(): \Illuminate\Redis\Connections\Connection {
        return $this->redis;
    }

    // Determine if the connection is a cluster connection.
    protected function isClusterConnection(): bool {
        return $this->redis->isCluster();
    }

    // Get the underlying Redis instance: its connection.
    public function getRedis(): \Illuminate\Redis\Connections\Connection {
        return $this->redis;
    }

    // Get the total size of all of the connection's queues.
    <<__Override>>
    public async function totalSize(): Awaitable<int> {
        $total = 0;
        foreach (await $this->allQueueNames() as $name)
            $total += await $this->size($name);
        return $total;
    }

    // Get the total number of pending jobs across all queues.
    <<__Override>>
    public async function totalPendingSize(): Awaitable<int> {
        $total = 0;
        foreach (await $this->allQueueNames() as $name)
            $total += await $this->pendingSize($name);
        return $total;
    }

    // Get the total number of delayed jobs across all queues.
    <<__Override>>
    public async function totalDelayedSize(): Awaitable<int> {
        $total = 0;
        foreach (await $this->allQueueNames() as $name)
            $total += await $this->delayedSize($name);
        return $total;
    }

    // Get the total number of reserved jobs across all queues.
    <<__Override>>
    public async function totalReservedSize(): Awaitable<int> {
        $total = 0;
        foreach (await $this->allQueueNames() as $name)
            $total += await $this->reservedSize($name);
        return $total;
    }

    // Get the pending jobs on the queue.
    <<__Override>>
    public async function pendingJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspect($queue, 'pending');
    }

    // Get the delayed jobs on the queue.
    <<__Override>>
    public async function delayedJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspect($queue, 'delayed');
    }

    // Get the reserved jobs on the queue.
    <<__Override>>
    public async function reservedJobs(
        ?string $queue = null,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspect($queue, 'reserved');
    }

    // Get the pending jobs across all queues.
    <<__Override>>
    public async function allPendingJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspectAll('pending');
    }

    // Get the delayed jobs across all queues.
    <<__Override>>
    public async function allDelayedJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspectAll('delayed');
    }

    // Get the reserved jobs across all queues.
    <<__Override>>
    public async function allReservedJobs(
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        return await $this->inspectAll('reserved');
    }

    private async function inspectAll(
        string $state,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        $jobs = vec[];
        foreach (await $this->allQueueNames() as $name)
            foreach ((await $this->inspect($name, $state))->all() as $job)
                $jobs[] = $job;
        return new Collection($jobs);
    }

    // The jobs of the queue in the given state: pending, delayed or
    // reserved.
    private async function inspect(
        ?string $queue,
        string $state,
    ): Awaitable<Collection<int, Jobs\InspectedJob>> {
        $target = $queue is null
            ? $this
            : $this->forQueue($this->resolveQueue($queue));
        $reply = await $target->script(LuaScripts::inspect(), vec[$state]);
        return new Collection(Vec\map(
            self::items($reply as string),
            $row ==> {
                $fields = $row as dict<_, _>;
                $id = ($fields['id'] ?? null) as string;
                $name = ($fields['name'] ?? null) as string;
                $attempts = ($fields['attempts'] ?? null) as int;
                $created = ($fields['queued_at'] ?? null) as ?int;
                $payload = \base64_decode(
                    ($fields['payload'] ?? null) as string,
                    true,
                );
                return new Jobs\InspectedJob(
                    $id,
                    $target->default,
                    $name,
                    $attempts,
                    dict[
                        'uuid' => $id,
                        'displayName' => $name,
                        'job' => $name,
                        'data' => $payload is string ? $payload : '',
                        'attempts' => $attempts,
                        'createdAt' => $created,
                    ],
                    $created,
                );
            },
        ));
    }

    // Get the names of all of the connection's queues.
    protected async function allQueueNames(): Awaitable<vec<string>> {
        $prefix = $this->redis->prefixed('');
        $names = keyset[];
        foreach (await $this->scanQueueKeys() as $key) {
            $slot = Str\strip_suffix(Str\strip_prefix($key, $prefix), ':data');
            if ($slot === '{jobs}') $names[] = 'default';
            else {
                $match = Regex\first_match($slot, re'/^\{jobs:(.+)\}$/');
                if ($match is nonnull) $names[] = $match[1];
            }
        }
        return vec($names);
    }

    // Get the job hash keys of all of the connection's queues.
    protected async function scanQueueKeys(): Awaitable<vec<string>> {
        $reply = await $this->redis
            ->request(vec['KEYS', $this->redis->prefixed('{jobs*}:data')]);
        return
            $reply is vec<_> ? Vec\map($reply, $key ==> $key as string) : vec[];
    }

    // Get the creation timestamp of the oldest pending job, excluding
    // delayed jobs.
    <<__Override>>
    public async function creationTimeOfOldestPendingJob(
        ?string $queue = null,
    ): Awaitable<?int> {
        $oldest = null;
        foreach ((await $this->pendingJobs($queue))->all() as $job) {
            $created = $job->createdAt;
            if ($created is nonnull && ($oldest is null || $created < $oldest))
                $oldest = $created;
        }
        return $oldest;
    }

    public function publish(
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void> {
        return $this->publishMany(vec[
            shape(
                'id' => $id,
                'name' => $name,
                'payload' => $payload,
                'at' => $at,
            ),
        ]);
    }

    <<__Override>>
    public async function publishMessage(
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        await $this->publishMany(vec[$message]);
    }

    <<__Override>>
    public async function publishMany(
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<void> {
        foreach (Vec\chunk($messages, 100) as $batch) {
            $args = vec[];
            foreach ($batch as $message) {
                $args[] = $message['id'];
                $args[] = \json_encode(shape(
                    'name' => $message['name'],
                    'payload' => \base64_encode($message['payload']),
                    'attempts' => 0,
                    'queued_at' => $message['queued_at'] ?? \time(),
                )) as string;
                $args[] = (string)$message['at'];
            }
            await $this->script(LuaScripts::bulkPush(), $args);
        }
    }

    private static function items(string $reply): vec<mixed> {
        return \json_decode($reply, true, 512, \JSON_FB_HACK_ARRAYS) as vec<_>;
    }

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        $token = SecureRandom\string(48, '0123456789abcdef');
        $reply = await $this->script(LuaScripts::pop(), vec[$token]);
        if ($reply is null) return null;
        $parts = self::items($reply as string);
        return shape(
            'id' => $parts[0] as string,
            'name' => $parts[1] as string,
            'payload' => \base64_decode($parts[2] as string, true) as string,
            'token' => $token,
            'attempts' => $parts[3] as int,
            'queued_at' => $parts[4] as int,
        );
    }

    public async function finish(
        \Hacklar\QueueJob $job,
        ?int $resumeAt,
    ): Awaitable<void> {
        await $this->script(
            LuaScripts::delete(),
            vec[
                $job['id'],
                $job['token'],
                $resumeAt is null ? '' : (string)$resumeAt,
            ],
        );
    }

    <<__Override>>
    public async function hold(
        \Hacklar\QueueJob $job,
        int $seconds,
    ): Awaitable<void> {
        await $this->script(
            LuaScripts::hold(),
            vec[$job['id'], $job['token'], (string)$seconds],
        );
    }

    <<__Override>>
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        await $this->script(
            LuaScripts::release(),
            vec[$job['id'], $job['token'], (string)$at],
        );
    }

    <<__Override>>
    public async function reject(
        \Hacklar\QueueJob $job,
        ?\Throwable $_failure = null,
    ): Awaitable<void> {
        await $this->script(LuaScripts::fail(), vec[$job['id'], $job['token']]);
    }

    <<__Override>>
    public async function clear(): Awaitable<int> {
        return (await $this->script(LuaScripts::clear(), vec[])) as int;
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        $reply = await $this->script(LuaScripts::size(), vec[]);
        $values = self::items($reply as string);
        return shape(
            'ready' => $values[0] as int,
            'delayed' => $values[1] as int,
            'reserved' => $values[2] as int,
            'failed' => $values[3] as int,
        );
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        $reply = await $this->script(LuaScripts::failed(), vec[]);
        $rows = self::items($reply as string);
        $result = vec[];
        foreach ($rows as $row) {
            $fields = $row as dict<_, _>;
            $result[] = dict[
                'id' => ($fields['id'] ?? null) as string,
                'name' => ($fields['name'] ?? null) as string,
                'attempts' => ($fields['attempts'] ?? null) as int,
            ];
        }
        return $result;
    }

    <<__Override>>
    public async function failedData(
        ?string $id,
    ): Awaitable<vec<FailedJobData>> {
        if ($id === '') return vec[];
        $reply = await $this->script(LuaScripts::failedData(), vec[$id ?? '']);
        return Vec\map(
            self::items($reply as string),
            $row ==> {
                $fields = $row as dict<_, _>;
                $encoded = $fields['payload'] ?? null;
                $payload = null;
                if ($encoded is string) {
                    $decoded = \base64_decode($encoded, true);
                    if ($decoded is string) $payload = $decoded;
                }
                return shape(
                    'id' => ($fields['id'] ?? null) as string,
                    'name' => ($fields['name'] ?? null) as string,
                    'attempts' => ($fields['attempts'] ?? null) as int,
                    'payload' => $payload,
                    'failed_at' => ($fields['failed_at'] ?? null) as int,
                );
            },
        );
    }

    <<__Override>>
    public async function failedCount(): Awaitable<int> {
        $count = await $this->script(LuaScripts::failedCount(), vec[]);
        return $count as int;
    }

    <<__Override>>
    public async function forgetFailed(
        ?string $id,
        int $before,
    ): Awaitable<int> {
        invariant($id !== '', 'Expected a failed job ID');
        $total = 0;
        do {
            $removed = await $this->script(
                LuaScripts::forgetFailed(),
                vec[$id ?? '', (string)$before],
            );
            $count = $removed as int;
            $total += $count;
        } while ($count === 500);
        return $total;
    }
    public async function retry(string $id): Awaitable<bool> {
        return await $this->script(LuaScripts::retry(), vec[$id]) === 1;
    }
}
