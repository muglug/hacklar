namespace Illuminate\Queue;

/**
 * Laravel's Lua scripts for the Redis queue. The Redis queue here keeps
 * each queue's jobs in one hash (KEYS[1]) with a sorted set of ready and
 * reserved jobs (KEYS[2]) and one of failed jobs (KEYS[3]), so the
 * scripts differ from Laravel's list-based ones: pop reserves by token,
 * and the Hack-only scripts settle and inspect jobs as the worker and the
 * failed-job commands need. Laravel's push, later and migrateExpiredJobs
 * are covered by bulkPush (an available-at score) and by pop, which
 * reserves expired reservations again.
 */
abstract final class LuaScripts {
    // Get the Lua script for pushing jobs onto the queue: ARGV holds (id, job,
    // available-at) triples, and a job already stored is left alone.
    public static function bulkPush(): string {
        return "for i=1,#ARGV,3 do
           if redis.call('HSETNX',KEYS[1],ARGV[i],ARGV[i+1]) == 1 then
             redis.call('ZADD',KEYS[2],ARGV[i+2],ARGV[i])
           end
         end
         return 1";
    }

    // Get the Lua script for popping the next ready job off the queue and
    // reserving it under the token in ARGV[1] for 60 seconds.
    public static function pop(): string {
        return "local now = tonumber(redis.call('TIME')[1])
       local id = redis.call('ZRANGEBYSCORE',KEYS[2],'-inf',now,'LIMIT',0,1)[1]
       if not id then return false end
       local job = cjson.decode(redis.call('HGET',KEYS[1],id))
       job.attempts = job.attempts + 1
       job.token = ARGV[1]
       job.queued_at = job.queued_at or now
       redis.call('ZADD',KEYS[2],now+60,id)
       redis.call('HSET',KEYS[1],id,cjson.encode(job))
       return cjson.encode({id,job.name,job.payload,job.attempts,job.queued_at})";
    }

    // Hack-only: delete a reserved job (ARGV[3] empty) or put it back, with
    // its attempts reset, for ARGV[3].
    public static function delete(): string {
        return "local data = redis.call('HGET',KEYS[1],ARGV[1])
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
       return 1";
    }

    // Hack-only: extend a reservation by ARGV[3] seconds.
    public static function hold(): string {
        return "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw and cjson.decode(raw).token == ARGV[2] then
         redis.call('ZADD',KEYS[2], tonumber(redis.call('TIME')[1])+tonumber(ARGV[3]),ARGV[1])
       end
       return 1";
    }

    // Get the Lua script for releasing a reserved job back onto the queue at
    // ARGV[3].
    public static function release(): string {
        return "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw then
         local job = cjson.decode(raw)
         if job.token == ARGV[2] then
           job.token = nil
           redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
           redis.call('ZADD',KEYS[2],ARGV[3],ARGV[1])
         end
       end
       return 1";
    }

    // Hack-only: move a reserved job to the failed set.
    public static function fail(): string {
        return "local raw = redis.call('HGET',KEYS[1],ARGV[1])
       if raw then
         local job = cjson.decode(raw)
         if job.token == ARGV[2] then
           job.token = nil
           redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
           redis.call('ZREM',KEYS[2],ARGV[1])
           redis.call('ZADD',KEYS[3],redis.call('TIME')[1],ARGV[1])
         end
       end
       return 1";
    }

    // Get the Lua script for removing all jobs from the queue (reserved jobs
    // stay).
    public static function clear(): string {
        return "local now = tonumber(redis.call('TIME')[1])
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
       return removed";
    }

    // Get the Lua script for computing the size of the queue: the ready,
    // delayed, reserved and failed counts.
    public static function size(): string {
        return "local now = redis.call('TIME')[1]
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
       return cjson.encode({ready,delayed,reserved,failed})";
    }

    // Hack-only: list the failed jobs.
    public static function failed(): string {
        return
            "local ids = redis.call('ZRANGEBYSCORE',KEYS[3],'-inf',redis.call('TIME')[1])
       local rows = {}
       for i,id in ipairs(ids) do
         local job = cjson.decode(redis.call('HGET',KEYS[1],id))
         rows[i] = {id=id,name=job.name,attempts=job.attempts}
       end
       if #ids == 0 then return '[]' end
       return cjson.encode(rows)";
    }

    // Hack-only: read the failed jobs (or the one in ARGV[1]) with their
    // payloads.
    public static function failedData(): string {
        return "local now = tonumber(redis.call('TIME')[1])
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
       return cjson.encode(rows)";
    }

    // Hack-only: count the failed jobs.
    public static function failedCount(): string {
        return
            "return redis.call('ZCOUNT',KEYS[3],'-inf',redis.call('TIME')[1])";
    }

    // Hack-only: delete up to 500 failed jobs failed before ARGV[2] (or the
    // one in ARGV[1]).
    public static function forgetFailed(): string {
        return
            "local cutoff = math.min(tonumber(redis.call('TIME')[1]), tonumber(ARGV[2]))
         local ids = {}
         if ARGV[1] == '' then
           ids = redis.call('ZRANGEBYSCORE',KEYS[3],'-inf',cutoff,'LIMIT',0,500)
         else
           local score = redis.call('ZSCORE',KEYS[3],ARGV[1])
           if score and tonumber(score) <= cutoff then ids = {ARGV[1]} end
         end
         for _,id in ipairs(ids) do redis.call('ZREM',KEYS[3],id) redis.call('HDEL',KEYS[1],id) end
         return #ids";
    }

    // Hack-only: move the failed job in ARGV[1] back onto the queue.
    public static function retry(): string {
        return "local score = redis.call('ZSCORE',KEYS[3],ARGV[1])
       if not score or tonumber(score) > tonumber(redis.call('TIME')[1]) then return 0 end
       local job = cjson.decode(redis.call('HGET',KEYS[1],ARGV[1]))
       job.attempts = 0
       job.queued_at = tonumber(redis.call('TIME')[1])
       job.token = nil
       redis.call('HSET',KEYS[1],ARGV[1],cjson.encode(job))
       redis.call('ZREM',KEYS[3],ARGV[1])
       redis.call('ZADD',KEYS[2],0,ARGV[1])
       return 1";
    }

    // Hack-only: list the jobs in the state ARGV[1] names: pending (due),
    // delayed (not yet due) or reserved (held under a live reservation).
    public static function inspect(): string {
        return "local now = tonumber(redis.call('TIME')[1])
       local ids = redis.call('ZRANGE',KEYS[2],0,-1,'WITHSCORES')
       local rows = {}
       for i=1,#ids,2 do
         local data = redis.call('HGET',KEYS[1],ids[i])
         if data then
           local job = cjson.decode(data)
           local state = 'pending'
           if tonumber(ids[i+1]) > now then
             if job.token == nil then state = 'delayed' else state = 'reserved' end
           end
           if state == ARGV[1] then
             rows[#rows+1] = {id=ids[i],name=job.name,payload=job.payload,attempts=job.attempts,queued_at=job.queued_at}
           end
         end
       end
       if #rows == 0 then return '[]' end
       return cjson.encode(rows)";
    }
}
