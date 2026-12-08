namespace Illuminate\Queue;

use namespace HH\Lib\{C, SecureRandom, Vec};
use type Hacklar\FailedJobData;
// Each script atomically updates the job data and the time-ordered indexes.
final class RedisQueue extends \Illuminate\Queue\Queue {
    use \Illuminate\Support\InteractsWithTime;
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
        private string $queue = 'default',
        string $connection = 'redis',
    ) {
        \Hacklar\JobQueue::validateQueue($queue);
        \Illuminate\Queue\QueueManager::validateName($connection);
        // The default connection retains its original rows. The colon reserves
        // named connection partitions outside the valid queue name space.
        $this->outboxPartition = $connection === 'redis'
            ? $queue
            : ':'.(\hash('sha256', $connection.':'.$queue) as string);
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
        return new \Illuminate\Queue\RedisQueue(
            $this->redis,
            $this->queue,
            $connection,
        );
    }

    private function script(
        string $lua,
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisScalar> {
        $slot =
            $this->queue === 'default' ? '{jobs}' : '{jobs:'.$this->queue.'}';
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
            await $this->script(
                "for i=1,#ARGV,3 do
           if redis.call('HSETNX',KEYS[1],ARGV[i],ARGV[i+1]) == 1 then
             redis.call('ZADD',KEYS[2],ARGV[i+2],ARGV[i])
           end
         end
         return 1",
                $args,
            );
        }
    }

    private static function items(string $reply): vec<mixed> {
        return \json_decode($reply, true, 512, \JSON_FB_HACK_ARRAYS) as vec<_>;
    }

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        $token = SecureRandom\string(48, '0123456789abcdef');
        $reply = await $this->script(
            "local now = tonumber(redis.call('TIME')[1])
       local id = redis.call('ZRANGEBYSCORE',KEYS[2],'-inf',now,'LIMIT',0,1)[1]
       if not id then return false end
       local job = cjson.decode(redis.call('HGET',KEYS[1],id))
       job.attempts = job.attempts + 1
       job.token = ARGV[1]
       job.queued_at = job.queued_at or now
       redis.call('ZADD',KEYS[2],now+60,id)
       redis.call('HSET',KEYS[1],id,cjson.encode(job))
       return cjson.encode({id,job.name,job.payload,job.attempts,job.queued_at})",
            vec[$token],
        );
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
            "local data = redis.call('HGET',KEYS[1],ARGV[1])
       if not data then return 0 end
       local job = cjson.decode(data)
       if job.token ~= ARGV[2] then return 0 end
       redis.call('ZREM',KEYS[3],ARGV[1])
       if ARGV[3] == '' then
         redis.call('ZREM',KEYS[2],ARGV[1])
         redis.call('HDEL',KEYS[1],ARGV[1])
       else
         job.token = nil
         job.attempts = 0
         redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
         redis.call('ZADD',KEYS[2],ARGV[3],ARGV[1])
       end
       return 1",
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
            "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw and cjson.decode(raw).token == ARGV[2] then
         redis.call('ZADD',KEYS[2], tonumber(redis.call('TIME')[1])+tonumber(ARGV[3]),ARGV[1])
       end
       return 1",
            vec[$job['id'], $job['token'], (string)$seconds],
        );
    }

    <<__Override>>
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        await $this->script(
            "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw then
         local job = cjson.decode(raw)
         if job.token == ARGV[2] then
           job.token = nil
           redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
           redis.call('ZADD',KEYS[2],ARGV[3],ARGV[1])
         end
       end
       return 1",
            vec[$job['id'], $job['token'], (string)$at],
        );
    }

    <<__Override>>
    public async function reject(
        \Hacklar\QueueJob $job,
        ?\Throwable $_failure = null,
    ): Awaitable<void> {
        await $this->script(
            "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw then
         local job = cjson.decode(raw)
         if job.token == ARGV[2] then
           job.token = nil
           redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
           redis.call('ZREM',KEYS[2],ARGV[1])
           redis.call('ZADD',KEYS[3],redis.call('TIME')[1],ARGV[1])
         end
       end
       return 1",
            vec[$job['id'], $job['token']],
        );
    }

    <<__Override>>
    public async function clear(): Awaitable<int> {
        return (
            await $this->script(
                "local now = tonumber(redis.call('TIME')[1])
       local ids = redis.call('ZRANGE',KEYS[2],0,-1,'WITHSCORES')
       local removed = 0
       for i=1,#ids,2 do
         local id = ids[i]
         local data = redis.call('HGET',KEYS[1],id)
         if data and (tonumber(ids[i+1]) <= now or cjson.decode(data).token == nil) then
           redis.call('ZREM',KEYS[2],id)
           removed = removed + redis.call('HDEL',KEYS[1],id)
         end
       end
       return removed",
                vec[],
            )
        ) as int;
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        $reply = await $this->script(
            "local now = redis.call('TIME')[1]
       local ready = redis.call('ZCOUNT',KEYS[2],'-inf',now)
       local failed = redis.call('ZCOUNT',KEYS[3],'-inf',now)
       local reserved = redis.call('ZCARD',KEYS[3]) - failed
       local delayed = 0
       for _,id in ipairs(redis.call('ZRANGEBYSCORE',KEYS[2],'('..now,'+inf')) do
         local data = redis.call('HGET',KEYS[1],id)
         if data then
           if cjson.decode(data).token == nil then delayed = delayed+1
           else reserved = reserved+1 end
         end
       end
       return cjson.encode({ready,delayed,reserved,failed})",
            vec[],
        );
        $values = self::items($reply as string);
        return shape(
            'ready' => $values[0] as int,
            'delayed' => $values[1] as int,
            'reserved' => $values[2] as int,
            'failed' => $values[3] as int,
        );
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        $reply = await $this->script(
            "local ids = redis.call('ZRANGEBYSCORE',KEYS[3],'-inf',redis.call('TIME')[1])
       local rows = {}
       for i,id in ipairs(ids) do
         local job = cjson.decode(redis.call('HGET',KEYS[1],id))
         rows[i] = {id=id,name=job.name,attempts=job.attempts}
       end
       if #ids == 0 then return '[]' end
       return cjson.encode(rows)",
            vec[],
        );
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
        $reply = await $this->script(
            "local now = tonumber(redis.call('TIME')[1])
       local ids = ARGV[1] == '' and redis.call('ZRANGEBYSCORE',KEYS[3],'-inf',now) or {ARGV[1]}
       local rows = {}
       for _,id in ipairs(ids) do
         local score = tonumber(redis.call('ZSCORE',KEYS[3],id))
         local data = redis.call('HGET',KEYS[1],id)
         if score and score <= now and data then
           local job = cjson.decode(data)
           rows[#rows+1] = {id=id,name=job.name,attempts=job.attempts,payload=job.payload,failed_at=score}
         end
       end
       if #rows == 0 then return '[]' end
       return cjson.encode(rows)",
            vec[$id ?? ''],
        );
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
        $count = await $this->script(
            "return redis.call('ZCOUNT',KEYS[3],'-inf',redis.call('TIME')[1])",
            vec[],
        );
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
                "local cutoff = math.min(tonumber(redis.call('TIME')[1]), tonumber(ARGV[2]))
         local ids = {}
         if ARGV[1] == '' then
           ids = redis.call('ZRANGEBYSCORE',KEYS[3],'-inf',cutoff,'LIMIT',0,500)
         else
           local score = redis.call('ZSCORE',KEYS[3],ARGV[1])
           if score and tonumber(score) <= cutoff then ids = {ARGV[1]} end
         end
         for _,id in ipairs(ids) do redis.call('ZREM',KEYS[3],id) redis.call('HDEL',KEYS[1],id) end
         return #ids",
                vec[$id ?? '', (string)$before],
            );
            $count = $removed as int;
            $total += $count;
        } while ($count === 500);
        return $total;
    }
    public async function retry(string $id): Awaitable<bool> {
        return await $this->script(
            "local score = redis.call('ZSCORE',KEYS[3],ARGV[1])
       if not score or tonumber(score) > tonumber(redis.call('TIME')[1]) then return 0 end
       local job = cjson.decode(redis.call('HGET',KEYS[1],ARGV[1]))
       job.attempts = 0
       job.queued_at = tonumber(redis.call('TIME')[1])
       job.token = nil
       redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
       redis.call('ZREM',KEYS[3],ARGV[1])
       redis.call('ZADD',KEYS[2],0,ARGV[1])
       return 1",
            vec[$id],
        ) ===
            1;
    }
}
