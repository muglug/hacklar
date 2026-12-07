namespace Illuminate\Cache;

abstract final class LuaScripts {
    // Sets the key with a TTL only when it does not exist.
    public static function add(): string {
        return
            "return redis.call('exists',KEYS[1])<1 and redis.call('setex',KEYS[1],ARGV[2],ARGV[1])";
    }

    // Extends an owned lock's TTL, or persists it for a TTL of 0.
    public static function refreshLock(): string {
        return 'if redis.call("get",KEYS[1]) == ARGV[1] then
    if tonumber(ARGV[2]) > 0 then
        return redis.call("expire",KEYS[1],ARGV[2])
    end
    redis.call("persist",KEYS[1])
    return 1
else
    return 0
end';
    }

    // Deletes the lock only when the owner still holds it.
    public static function releaseLock(): string {
        return 'if redis.call("get",KEYS[1]) == ARGV[1] then
    return redis.call("del",KEYS[1])
else
    return 0
end';
    }
}
