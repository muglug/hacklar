# The Redis commands bin/redis-commands writes into
# src/HackCompat/Redis/RedisCommands.hack: phpredis' method names, which are
# the names Laravel's Redis facade documents, with typed parameters, the
# command each sends and the decoder for its reply.
#
#   name(kind $param [= default], ...) -> decoder = TEMPLATE
#   name(kind $param [= default], ...) -> decoder := HACK-EXPRESSION
#
# Parameter kinds:
#   key, ?key          a key; the connection prefix is applied
#   keys, key...       keys (a vec, or variadic); each is prefixed
#   kdict              dict<string, string> of key => value; keys prefixed
#   string, ?string, int, ?int, float, bool, ?bool, string...
#   vec<string>, ?vec<string>, vec<float>, ?vec<float>
#   dict               dict<string, string> of field => value pairs
#   scores             dict<string, float> of member => score
# Template tokens:
#   $param             the parameter's arguments (none for a bool)
#   #$param            the number of items of a vec or dict parameter
#   [ ... ]            emitted when each parameter in it is set: nonnull,
#                      true, or different from its default
#   anything else      a literal argument
# The := form gives a Hack expression of type vec<string> for commands
# whose arguments the template cannot spell; $this->prefixed() prefixes
# a key there. Decoders are the RedisCodec methods; see DECODERS in the
# generator for the Hack type each returns.

# Strings
append(key $key, string $value) -> int = APPEND $key $value
decr(key $key, int $by = 1) -> int = DECRBY $key $by
decrBy(key $key, int $value) -> int = DECRBY $key $value
delifeq(key $key, string $value) -> int = DELIFEQ $key $value
get(key $key) -> nullableString = GET $key
getDel(key $key) -> nullableString = GETDEL $key
getEx(key $key, vec<string> $options = vec[]) -> nullableString = GETEX $key $options
getRange(key $key, int $start, int $end) -> string = GETRANGE $key $start $end
getset(key $key, string $value) -> nullableString = GETSET $key $value
incr(key $key, int $by = 1) -> int = INCRBY $key $by
incrBy(key $key, int $value) -> int = INCRBY $key $value
incrByFloat(key $key, float $value) -> float = INCRBYFLOAT $key $value
lcs(key $key1, key $key2, ?vec<string> $options = null) -> reply = LCS $key1 $key2 [$options]
mget(keys $keys) -> nullableStrings = MGET $keys
mset(kdict $key_values) -> ok = MSET $key_values
msetnx(kdict $key_values) -> bool = MSETNX $key_values
psetex(key $key, int $expire, string $value) -> ok = PSETEX $key $expire $value
set(key $key, string $value, ?string $expireResolution = null, ?int $expireTTL = null, ?string $flag = null) -> ok = SET $key $value [$expireResolution $expireTTL] [$flag]
setex(key $key, int $expire, string $value) -> ok = SETEX $key $expire $value
setnx(key $key, string $value) -> bool = SETNX $key $value
setRange(key $key, int $index, string $value) -> int = SETRANGE $key $index $value
strlen(key $key) -> int = STRLEN $key

# Bitmaps
bitcount(key $key, int $start = 0, int $end = -1, bool $bybit = false) -> int = BITCOUNT $key $start $end [BIT $bybit]
bitop(string $operation, key $deskey, key $srckey, key... $other_keys) -> int = BITOP $operation $deskey $srckey $other_keys
bitpos(key $key, bool $bit, int $start = 0, int $end = -1, bool $bybit = false) -> int := Vec\concat(vec['BITPOS', $this->prefixed($key), $bit ? '1' : '0', (string)$start, (string)$end], $bybit ? vec['BIT'] : vec[])
getBit(key $key, int $idx) -> int = GETBIT $key $idx
setBit(key $key, int $idx, bool $value) -> int := vec['SETBIT', $this->prefixed($key), (string)$idx, $value ? '1' : '0']

# Lists
blPop(keys $key_or_keys, float $timeout_or_key) -> nullableStringList = BLPOP $key_or_keys $timeout_or_key
brPop(keys $key_or_keys, float $timeout_or_key) -> nullableStringList = BRPOP $key_or_keys $timeout_or_key
brpoplpush(key $src, key $dst, float $timeout) -> nullableString = BRPOPLPUSH $src $dst $timeout
blmove(key $src, key $dst, string $wherefrom, string $whereto, float $timeout) -> nullableString = BLMOVE $src $dst $wherefrom $whereto $timeout
blmpop(float $timeout, keys $keys, string $from, int $count = 1) -> keyedList = BLMPOP $timeout #$keys $keys $from COUNT $count
lmpop(keys $keys, string $from, int $count = 1) -> keyedList = LMPOP #$keys $keys $from COUNT $count
lInsert(key $key, string $pos, string $pivot, string $value) -> int = LINSERT $key $pos $pivot $value
lLen(key $key) -> int = LLEN $key
lMove(key $src, key $dst, string $wherefrom, string $whereto) -> nullableString = LMOVE $src $dst $wherefrom $whereto
lPop(key $key, int $count = 0) -> reply = LPOP $key [$count]
lPos(key $key, string $value, ?vec<string> $options = null) -> reply = LPOS $key $value [$options]
lPush(key $key, string... $elements) -> int = LPUSH $key $elements
lPushx(key $key, string $value) -> int = LPUSHX $key $value
lSet(key $key, int $index, string $value) -> ok = LSET $key $index $value
lindex(key $key, int $index) -> nullableString = LINDEX $key $index
lrange(key $key, int $start, int $end) -> strings = LRANGE $key $start $end
lrem(key $key, int $count, string $value) -> int = LREM $key $count $value
ltrim(key $key, int $start, int $end) -> ok = LTRIM $key $start $end
rPop(key $key, int $count = 0) -> reply = RPOP $key [$count]
rPush(key $key, string... $elements) -> int = RPUSH $key $elements
rPushx(key $key, string $value) -> int = RPUSHX $key $value
rpoplpush(key $srckey, key $dstkey) -> nullableString = RPOPLPUSH $srckey $dstkey

# Hashes
hDel(key $key, string $field, string... $other_fields) -> int = HDEL $key $field $other_fields
hExists(key $key, string $field) -> bool = HEXISTS $key $field
hGet(key $key, string $member) -> nullableString = HGET $key $member
hGetAll(key $key) -> map = HGETALL $key
hIncrBy(key $key, string $field, int $value) -> int = HINCRBY $key $field $value
hIncrByFloat(key $key, string $field, float $value) -> float = HINCRBYFLOAT $key $field $value
hKeys(key $key) -> strings = HKEYS $key
hLen(key $key) -> int = HLEN $key
hMget(key $key, vec<string> $fields) -> nullableStrings = HMGET $key $fields
hMset(key $key, dict $fieldvals) -> ok = HMSET $key $fieldvals
hRandField(key $key, ?vec<string> $options = null) -> reply = HRANDFIELD $key [$options]
hSet(key $key, string... $fields_and_vals) -> int = HSET $key $fields_and_vals
hSetNx(key $key, string $field, string $value) -> bool = HSETNX $key $field $value
hStrLen(key $key, string $field) -> int = HSTRLEN $key $field
hVals(key $key) -> strings = HVALS $key
hexpire(key $key, int $ttl, vec<string> $fields, ?string $mode = null) -> ints = HEXPIRE $key $ttl [$mode] FIELDS #$fields $fields
hpexpire(key $key, int $ttl, vec<string> $fields, ?string $mode = null) -> ints = HPEXPIRE $key $ttl [$mode] FIELDS #$fields $fields
hexpireat(key $key, int $time, vec<string> $fields, ?string $mode = null) -> ints = HEXPIREAT $key $time [$mode] FIELDS #$fields $fields
hpexpireat(key $key, int $mstime, vec<string> $fields, ?string $mode = null) -> ints = HPEXPIREAT $key $mstime [$mode] FIELDS #$fields $fields
httl(key $key, vec<string> $fields) -> ints = HTTL $key FIELDS #$fields $fields
hpttl(key $key, vec<string> $fields) -> ints = HPTTL $key FIELDS #$fields $fields
hexpiretime(key $key, vec<string> $fields) -> ints = HEXPIRETIME $key FIELDS #$fields $fields
hpexpiretime(key $key, vec<string> $fields) -> ints = HPEXPIRETIME $key FIELDS #$fields $fields
hpersist(key $key, vec<string> $fields) -> ints = HPERSIST $key FIELDS #$fields $fields
hgetex(key $key, vec<string> $fields, ?vec<string> $expiry = null) -> nullableStrings = HGETEX $key [$expiry] FIELDS #$fields $fields
hsetex(key $key, dict $fields, ?vec<string> $expiry = null) -> int = HSETEX $key [$expiry] FIELDS #$fields $fields
hgetdel(key $key, vec<string> $fields) -> nullableStrings = HGETDEL $key FIELDS #$fields $fields
hscan(key $key, string $iterator, ?string $pattern = null, int $count = 0) -> hashScan = HSCAN $key $iterator [MATCH $pattern] [COUNT $count]

# Keys and expiry
copy(key $src, key $dst, ?vec<string> $options = null) -> bool = COPY $src $dst [$options]
del(key $key, key... $other_keys) -> int = DEL $key $other_keys
dump(key $key) -> nullableString = DUMP $key
exists(key $key, key... $other_keys) -> int = EXISTS $key $other_keys
expire(key $key, int $timeout, ?string $mode = null) -> bool = EXPIRE $key $timeout [$mode]
expireAt(key $key, int $timestamp, ?string $mode = null) -> bool = EXPIREAT $key $timestamp [$mode]
expiretime(key $key) -> int = EXPIRETIME $key
keys(key $pattern) -> strings = KEYS $pattern
move(key $key, int $index) -> bool = MOVE $key $index
object(string $subcommand, key $key) -> reply = OBJECT $subcommand $key
persist(key $key) -> bool = PERSIST $key
pexpire(key $key, int $timeout, ?string $mode = null) -> bool = PEXPIRE $key $timeout [$mode]
pexpireAt(key $key, int $timestamp, ?string $mode = null) -> bool = PEXPIREAT $key $timestamp [$mode]
pexpiretime(key $key) -> int = PEXPIRETIME $key
pttl(key $key) -> int = PTTL $key
randomKey() -> nullableString = RANDOMKEY
rename(key $old_name, key $new_name) -> ok = RENAME $old_name $new_name
renameNx(key $key_src, key $key_dst) -> bool = RENAMENX $key_src $key_dst
restore(key $key, int $ttl, string $value, ?vec<string> $options = null) -> ok = RESTORE $key $ttl $value [$options]
scan(string $iterator, ?string $pattern = null, int $count = 0, ?string $type = null) -> scan = SCAN $iterator [MATCH $pattern] [COUNT $count] [TYPE $type]
sort(key $key, ?vec<string> $options = null) -> reply = SORT $key [$options]
sort_ro(key $key, ?vec<string> $options = null) -> strings = SORT_RO $key [$options]
touch(key $key_or_array, key... $more_keys) -> int = TOUCH $key_or_array $more_keys
ttl(key $key) -> int = TTL $key
type(key $key) -> string = TYPE $key
unlink(key $key, key... $other_keys) -> int = UNLINK $key $other_keys
wait(int $numreplicas, int $timeout) -> int = WAIT $numreplicas $timeout
waitaof(int $numlocal, int $numreplicas, int $timeout) -> ints = WAITAOF $numlocal $numreplicas $timeout

# Server
acl(string $subcmd, string... $args) -> reply = ACL $subcmd $args
bgSave() -> status = BGSAVE
bgrewriteaof() -> status = BGREWRITEAOF
config(string $operation, ?string $key_or_settings = null, ?string $value = null) -> reply = CONFIG $operation [$key_or_settings] [$value]
dbSize() -> int = DBSIZE
debug(key $key) -> string = DEBUG OBJECT $key
echo(string $str) -> string = ECHO $str
failover(?vec<string> $to = null, bool $abort = false, int $timeout = 0) -> ok = FAILOVER [TO $to] [ABORT $abort] [TIMEOUT $timeout]
flushAll(?bool $sync = null) -> ok := Vec\concat(vec['FLUSHALL'], $sync is null ? vec[] : vec[$sync ? 'SYNC' : 'ASYNC'])
flushDB(?bool $sync = null) -> ok := Vec\concat(vec['FLUSHDB'], $sync is null ? vec[] : vec[$sync ? 'SYNC' : 'ASYNC'])
function(string $operation, string... $args) -> reply = FUNCTION $operation $args
info(string... $sections) -> info = INFO $sections
lastSave() -> int = LASTSAVE
ping(?string $message = null) -> string = PING [$message]
pubsub(string $command, vec<string> $arg = vec[]) -> reply = PUBSUB $command $arg
rawcommand(string $command, string... $args) -> reply = $command $args
replicaof(?string $host = null, int $port = 6379) -> ok := $host is null ? vec['REPLICAOF', 'NO', 'ONE'] : vec['REPLICAOF', $host, (string)$port]
role() -> reply = ROLE
save() -> ok = SAVE
script(string $command, string... $args) -> reply = SCRIPT $command $args
slowlog(string $operation, int $length = 0) -> reply = SLOWLOG $operation [$length]
swapdb(int $src, int $dst) -> ok = SWAPDB $src $dst
time() -> strings = TIME

# Scripting; EVAL's keys and arguments are sent as given, as phpredis does
eval(string $script, int $numberOfKeys, string... $arguments) -> reply = EVAL $script $numberOfKeys $arguments
evalsha(string $script, int $numkeys, string... $arguments) -> reply = EVALSHA $script $numkeys $arguments
eval_ro(string $script_sha, vec<string> $args = vec[], int $num_keys = 0) -> reply = EVAL_RO $script_sha $num_keys $args
evalsha_ro(string $sha1, vec<string> $args = vec[], int $num_keys = 0) -> reply = EVALSHA_RO $sha1 $num_keys $args
fcall(string $fn, keys $keys = vec[], vec<string> $args = vec[]) -> reply = FCALL $fn #$keys $keys $args
fcall_ro(string $fn, keys $keys = vec[], vec<string> $args = vec[]) -> reply = FCALL_RO $fn #$keys $keys $args

# Geo
geoadd(key $key, float $lng, float $lat, string $member, string... $other_triples_and_options) -> int = GEOADD $key $lng $lat $member $other_triples_and_options
geodist(key $key, string $src, string $dst, ?string $unit = null) -> nullableFloat = GEODIST $key $src $dst [$unit]
geohash(key $key, string $member, string... $other_members) -> nullableStrings = GEOHASH $key $member $other_members
geopos(key $key, string $member, string... $other_members) -> positions = GEOPOS $key $member $other_members
georadius(key $key, float $lng, float $lat, float $radius, string $unit, vec<string> $options = vec[]) -> reply = GEORADIUS $key $lng $lat $radius $unit $options
georadius_ro(key $key, float $lng, float $lat, float $radius, string $unit, vec<string> $options = vec[]) -> reply = GEORADIUS_RO $key $lng $lat $radius $unit $options
georadiusbymember(key $key, string $member, float $radius, string $unit, vec<string> $options = vec[]) -> reply = GEORADIUSBYMEMBER $key $member $radius $unit $options
georadiusbymember_ro(key $key, string $member, float $radius, string $unit, vec<string> $options = vec[]) -> reply = GEORADIUSBYMEMBER_RO $key $member $radius $unit $options
geosearch(key $key, vec<string> $position, vec<float> $shape, string $unit, vec<string> $options = vec[]) -> reply := Vec\concat(vec['GEOSEARCH', $this->prefixed($key)], RedisCodec::geoShape($position, $shape, $unit), $options)
geosearchstore(key $dst, key $src, vec<string> $position, vec<float> $shape, string $unit, vec<string> $options = vec[]) -> int := Vec\concat(vec['GEOSEARCHSTORE', $this->prefixed($dst), $this->prefixed($src)], RedisCodec::geoShape($position, $shape, $unit), $options)

# HyperLogLog
pfadd(key $key, vec<string> $elements) -> int = PFADD $key $elements
pfcount(keys $key_or_keys) -> int = PFCOUNT $key_or_keys
pfmerge(key $dst, keys $srckeys) -> ok = PFMERGE $dst $srckeys

# Sets
sAdd(key $key, string $value, string... $other_values) -> int = SADD $key $value $other_values
sAddArray(key $key, vec<string> $values) -> int = SADD $key $values
sDiff(key $key, key... $other_keys) -> strings = SDIFF $key $other_keys
sDiffStore(key $dst, key $key, key... $other_keys) -> int = SDIFFSTORE $dst $key $other_keys
sInter(key $key, key... $other_keys) -> strings = SINTER $key $other_keys
sInterStore(key $key, key... $other_keys) -> int = SINTERSTORE $key $other_keys
sintercard(keys $keys, int $limit = -1) -> int = SINTERCARD #$keys $keys [LIMIT $limit]
sMembers(key $key) -> strings = SMEMBERS $key
sMisMember(key $key, string $member, string... $other_members) -> bools = SMISMEMBER $key $member $other_members
sMove(key $src, key $dst, string $value) -> bool = SMOVE $src $dst $value
sPop(key $key, int $count = 0) -> reply = SPOP $key [$count]
sRandMember(key $key, int $count = 0) -> reply = SRANDMEMBER $key [$count]
sUnion(key $key, key... $other_keys) -> strings = SUNION $key $other_keys
sUnionStore(key $dst, key $key, key... $other_keys) -> int = SUNIONSTORE $dst $key $other_keys
scard(key $key) -> int = SCARD $key
sismember(key $key, string $value) -> bool = SISMEMBER $key $value
srem(key $key, string $value, string... $other_values) -> int = SREM $key $value $other_values
sscan(key $key, string $iterator, ?string $pattern = null, int $count = 0) -> scan = SSCAN $key $iterator [MATCH $pattern] [COUNT $count]

# Sorted sets; replies whose shape WITHSCORES changes are returned as the raw reply
zAdd(key $key, scores $score_or_options, vec<string> $options = vec[]) -> int = ZADD $key $options $score_or_options
zCard(key $key) -> int = ZCARD $key
zCount(key $key, string $start, string $end) -> int = ZCOUNT $key $start $end
zIncrBy(key $key, float $value, string $member) -> float = ZINCRBY $key $value $member
zLexCount(key $key, string $min, string $max) -> int = ZLEXCOUNT $key $min $max
zMscore(key $key, string $member, string... $other_members) -> nullableFloats = ZMSCORE $key $member $other_members
zPopMax(key $key, ?int $count = null) -> scoreMap = ZPOPMAX $key [$count]
zPopMin(key $key, ?int $count = null) -> scoreMap = ZPOPMIN $key [$count]
zRange(key $key, string $start, string $end, ?vec<string> $options = null) -> reply = ZRANGE $key $start $end [$options]
zRangeByLex(key $key, string $min, string $max, int $offset = -1, int $count = -1) -> strings = ZRANGEBYLEX $key $min $max [LIMIT $offset $count]
zRangeByScore(key $key, string $start, string $end, vec<string> $options = vec[]) -> reply = ZRANGEBYSCORE $key $start $end $options
zrangestore(key $dstkey, key $srckey, string $start, string $end, ?vec<string> $options = null) -> int = ZRANGESTORE $dstkey $srckey $start $end [$options]
zRandMember(key $key, ?vec<string> $options = null) -> reply = ZRANDMEMBER $key [$options]
zRank(key $key, string $member) -> nullableInt = ZRANK $key $member
zRem(key $key, string $member, string... $other_members) -> int = ZREM $key $member $other_members
zRemRangeByLex(key $key, string $min, string $max) -> int = ZREMRANGEBYLEX $key $min $max
zRemRangeByRank(key $key, int $start, int $end) -> int = ZREMRANGEBYRANK $key $start $end
zRemRangeByScore(key $key, string $start, string $end) -> int = ZREMRANGEBYSCORE $key $start $end
zRevRange(key $key, int $start, int $end, bool $scores = false) -> reply = ZREVRANGE $key $start $end [WITHSCORES $scores]
zRevRangeByLex(key $key, string $max, string $min, int $offset = -1, int $count = -1) -> strings = ZREVRANGEBYLEX $key $max $min [LIMIT $offset $count]
zRevRangeByScore(key $key, string $max, string $min, vec<string> $options = vec[]) -> reply = ZREVRANGEBYSCORE $key $max $min $options
zRevRank(key $key, string $member) -> nullableInt = ZREVRANK $key $member
zScore(key $key, string $member) -> nullableFloat = ZSCORE $key $member
zdiff(keys $keys, ?vec<string> $options = null) -> reply = ZDIFF #$keys $keys [$options]
zdiffstore(key $dst, keys $keys) -> int = ZDIFFSTORE $dst #$keys $keys
zinter(keys $keys, ?vec<float> $weights = null, ?vec<string> $options = null) -> reply = ZINTER #$keys $keys [WEIGHTS $weights] [$options]
zintercard(keys $keys, int $limit = -1) -> int = ZINTERCARD #$keys $keys [LIMIT $limit]
zinterstore(key $dst, keys $keys, ?vec<float> $weights = null, ?string $aggregate = null) -> int = ZINTERSTORE $dst #$keys $keys [WEIGHTS $weights] [AGGREGATE $aggregate]
zmpop(keys $keys, string $from, int $count = 1) -> keyedScores = ZMPOP #$keys $keys $from COUNT $count
bzmpop(float $timeout, keys $keys, string $from, int $count = 1) -> keyedScores = BZMPOP $timeout #$keys $keys $from COUNT $count
bzPopMax(keys $key, float $timeout_or_key) -> nullableStringList = BZPOPMAX $key $timeout_or_key
bzPopMin(keys $key, float $timeout_or_key) -> nullableStringList = BZPOPMIN $key $timeout_or_key
zscan(key $key, string $iterator, ?string $pattern = null, int $count = 0) -> sortedSetScan = ZSCAN $key $iterator [MATCH $pattern] [COUNT $count]
zunion(keys $keys, ?vec<float> $weights = null, ?vec<string> $options = null) -> reply = ZUNION #$keys $keys [WEIGHTS $weights] [$options]
zunionstore(key $dst, keys $keys, ?vec<float> $weights = null, ?string $aggregate = null) -> int = ZUNIONSTORE $dst #$keys $keys [WEIGHTS $weights] [AGGREGATE $aggregate]

# Streams
xack(key $key, string $group, vec<string> $ids) -> int = XACK $key $group $ids
xadd(key $key, string $id, dict $values, int $maxlen = 0, bool $approx = false, bool $nomkstream = false) -> nullableString := Vec\concat(vec['XADD', $this->prefixed($key)], $nomkstream ? vec['NOMKSTREAM'] : vec[], $maxlen > 0 ? ($approx ? vec['MAXLEN', '~', (string)$maxlen] : vec['MAXLEN', (string)$maxlen]) : vec[], vec[$id], RedisCodec::pairs($values))
xautoclaim(key $key, string $group, string $consumer, int $min_idle, string $start, int $count = -1, bool $justid = false) -> reply = XAUTOCLAIM $key $group $consumer $min_idle $start [COUNT $count] [JUSTID $justid]
xclaim(key $key, string $group, string $consumer, int $min_idle, vec<string> $ids, vec<string> $options = vec[]) -> reply = XCLAIM $key $group $consumer $min_idle $ids $options
xdel(key $key, vec<string> $ids) -> int = XDEL $key $ids
xgroup(string $operation, ?key $key = null, ?string $group = null, ?string $id_or_consumer = null, bool $mkstream = false, int $entries_read = -2) -> reply = XGROUP $operation [$key] [$group] [$id_or_consumer] [MKSTREAM $mkstream] [ENTRIESREAD $entries_read]
xinfo(string $operation, ?key $arg1 = null, ?string $arg2 = null, int $count = -1) -> reply = XINFO $operation [$arg1] [$arg2] [COUNT $count]
xlen(key $key) -> int = XLEN $key
xpending(key $key, string $group, ?string $start = null, ?string $end = null, int $count = -1, ?string $consumer = null) -> reply = XPENDING $key $group [$start $end $count] [$consumer]
xrange(key $key, string $start, string $end, int $count = -1) -> entries = XRANGE $key $start $end [COUNT $count]
xread(kdict $streams, int $count = -1, int $block = -1) -> streams := Vec\concat(vec['XREAD'], $count > 0 ? vec['COUNT', (string)$count] : vec[], $block >= 0 ? vec['BLOCK', (string)$block] : vec[], vec['STREAMS'], Vec\map(Vec\keys($streams), $stream ==> $this->prefixed($stream)), vec($streams))
xreadgroup(string $group, string $consumer, kdict $streams, int $count = 1, int $block = 1) -> streams := Vec\concat(vec['XREADGROUP', 'GROUP', $group, $consumer], $count > 0 ? vec['COUNT', (string)$count] : vec[], $block >= 0 ? vec['BLOCK', (string)$block] : vec[], vec['STREAMS'], Vec\map(Vec\keys($streams), $stream ==> $this->prefixed($stream)), vec($streams))
xrevrange(key $key, string $end, string $start, int $count = -1) -> entries = XREVRANGE $key $end $start [COUNT $count]
xtrim(key $key, string $threshold, bool $approx = false, bool $minid = false, int $limit = -1) -> int := Vec\concat(vec['XTRIM', $this->prefixed($key), $minid ? 'MINID' : 'MAXLEN'], $approx ? vec['~'] : vec[], vec[$threshold], $limit >= 0 ? vec['LIMIT', (string)$limit] : vec[])

# Vector sets
vadd(key $key, vec<float> $values, string $element, ?vec<string> $options = null) -> int = VADD $key VALUES #$values $values $element [$options]
vsim(key $key, string $member, ?vec<string> $options = null) -> reply = VSIM $key ELE $member [$options]
vcard(key $key) -> int = VCARD $key
vdim(key $key) -> int = VDIM $key
vinfo(key $key) -> reply = VINFO $key
vismember(key $key, string $member) -> bool = VISMEMBER $key $member
vemb(key $key, string $member, bool $raw = false) -> reply = VEMB $key $member [RAW $raw]
vrandmember(key $key, int $count = 0) -> reply = VRANDMEMBER $key [$count]
vrange(key $key, string $min, string $max, int $count = -1) -> strings = VRANGE $key $min $max [$count]
vrem(key $key, string $member) -> int = VREM $key $member
vsetattr(key $key, string $member, string $attributes) -> int = VSETATTR $key $member $attributes
vgetattr(key $key, string $member) -> nullableString = VGETATTR $key $member
vlinks(key $key, string $member, bool $withscores = false) -> reply = VLINKS $key $member [WITHSCORES $withscores]
