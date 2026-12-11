namespace Hacklar\Test\Laravel\Redis;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Redis\Connections\{Connection, RedisCommandEvent};
use type Illuminate\Redis\Events\CommandExecuted;

/**
 * Port of laravel/framework tests/Redis/RedisConnectionTest.php, over the
 * typed command methods bin/redis-commands generates, plus a case for each
 * command family the upstream file does not reach (lists, sets, geo,
 * bitmaps, streams, hash field expiry, keys and server commands).
 *
 * The cases run against the configured server when TEST_LARAVEL_REDIS=1
 * (make test-redis sets it). Each case uses keys under a random name
 * instead of flushing the database, so testItFlushes and
 * testItFlushesAsynchronous are left out. Hack-forced differences:
 * - zadd takes a member => score dict and an options vec, not PHP's
 *   variadic score/member list; zinterstore and zunionstore take phpredis'
 *   weights and aggregate arguments instead of Laravel's options array.
 * - A reply whose shape WITHSCORES or a count changes (zrange,
 *   zrangebyscore, spop) is the raw RESP reply.
 * - EVAL sends its keys as given, as phpredis does, so the case prefixes
 *   the key itself.
 * Left out: testItRunsPipes and testItRunsTransactions (pipeline() takes
 * the commands as a vec; tests/redis.hack covers it), testItPersistsConnection
 * and testPhpRedisScanOption (phpredis client options), testMacroable (no
 * runtime macros), and the transaction/pipeline failure cases (no
 * client-side MULTI state; see the omissions of multi/exec).
 */
final class RedisConnectionTest extends TestCase {
    private string $prefix = '';

    <<__Override>>
    protected function setUp(): void {
        $this->prefix = 'redis-connection-test-'.\bin2hex(\random_bytes(6)).':';
    }

    private function k(string $name): string {
        return $this->prefix.$name;
    }

    public async function testItSetsValuesWithExpiry(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('one'), 'mohamed', 'EX', 5, 'NX');
        self::assertSame('mohamed', await $redis->get($this->k('one')));
        self::assertNotEquals(-1, await $redis->ttl($this->k('one')));
        // It doesn't override when NX mode
        self::assertFalse(
            await $redis->set($this->k('one'), 'taylor', 'EX', 5, 'NX'),
        );
        self::assertSame('mohamed', await $redis->get($this->k('one')));
        // It overrides when XX mode
        await $redis->set($this->k('one'), 'taylor', 'EX', 5, 'XX');
        self::assertSame('taylor', await $redis->get($this->k('one')));
        // It fails if XX mode is on and key doesn't exist
        await $redis->set($this->k('two'), 'taylor', 'PX', 5, 'XX');
        self::assertNull(await $redis->get($this->k('two')));
        await $redis->set($this->k('three'), 'mohamed', 'PX', 5000);
        self::assertSame('mohamed', await $redis->get($this->k('three')));
        self::assertNotEquals(-1, await $redis->ttl($this->k('three')));
        self::assertNotEquals(-1, await $redis->pttl($this->k('three')));
        await $redis->setex($this->k('four'), 10, 'x');
        self::assertGreaterThan(0, await $redis->ttl($this->k('four')));
        await $redis->del($this->k('one'), $this->k('three'), $this->k('four'));
    }

    public async function testItDeletesKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('one'), 'mohamed');
        await $redis->set($this->k('two'), 'mohamed');
        await $redis->set($this->k('three'), 'mohamed');
        self::assertSame(1, await $redis->del($this->k('one')));
        self::assertNull(await $redis->get($this->k('one')));
        self::assertNotNull(await $redis->get($this->k('two')));
        self::assertNotNull(await $redis->get($this->k('three')));
        self::assertSame(
            2,
            await $redis->del($this->k('two'), $this->k('three')),
        );
        self::assertNull(await $redis->get($this->k('two')));
        self::assertNull(await $redis->get($this->k('three')));
    }

    public async function testItChecksForExistence(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('one'), 'mohamed');
        await $redis->set($this->k('two'), 'mohamed');
        self::assertSame(1, await $redis->exists($this->k('one')));
        self::assertSame(0, await $redis->exists($this->k('nothing')));
        self::assertSame(
            2,
            await $redis->exists($this->k('one'), $this->k('two')),
        );
        self::assertSame(
            2,
            await $redis->exists(
                $this->k('one'),
                $this->k('two'),
                $this->k('nothing'),
            ),
        );
        await $redis->del($this->k('one'), $this->k('two'));
    }

    public async function testItExpiresKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('one'), 'mohamed');
        self::assertSame(-1, await $redis->ttl($this->k('one')));
        self::assertTrue(await $redis->expire($this->k('one'), 10));
        self::assertNotEquals(-1, await $redis->ttl($this->k('one')));
        self::assertFalse(await $redis->expire($this->k('nothing'), 10));
        await $redis->set($this->k('two'), 'mohamed');
        self::assertSame(-1, await $redis->ttl($this->k('two')));
        self::assertTrue(await $redis->pexpire($this->k('two'), 10000));
        self::assertNotEquals(-1, await $redis->pttl($this->k('two')));
        self::assertFalse(await $redis->pexpire($this->k('nothing'), 10));
        self::assertTrue(await $redis->persist($this->k('two')));
        self::assertSame(-1, await $redis->ttl($this->k('two')));
        self::assertTrue(
            await $redis->expireAt($this->k('two'), \time() + 100),
        );
        self::assertGreaterThan(
            \time(),
            await $redis->expiretime($this->k('two')),
        );
        await $redis->del($this->k('one'), $this->k('two'));
    }

    public async function testItRenamesKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('one'), 'mohamed');
        await $redis->rename($this->k('one'), $this->k('two'));
        self::assertNull(await $redis->get($this->k('one')));
        self::assertSame('mohamed', await $redis->get($this->k('two')));
        await $redis->set($this->k('three'), 'adam');
        self::assertFalse(
            await $redis->renameNx($this->k('two'), $this->k('three')),
        );
        self::assertSame('mohamed', await $redis->get($this->k('two')));
        self::assertSame('adam', await $redis->get($this->k('three')));
        self::assertTrue(
            await $redis->renameNx($this->k('two'), $this->k('four')),
        );
        self::assertNull(await $redis->get($this->k('two')));
        self::assertSame('mohamed', await $redis->get($this->k('four')));
        self::assertSame('adam', await $redis->get($this->k('three')));
        await $redis->del($this->k('three'), $this->k('four'));
    }

    public async function testItAddsMembersToSortedSet(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        self::assertSame(1, await $redis->zAdd($set, dict['mohamed' => 1.0]));
        self::assertSame(1.0, await $redis->zScore($set, 'mohamed'));
        self::assertSame(
            2,
            await $redis->zAdd($set, dict['taylor' => 2.0, 'adam' => 3.0]),
        );
        self::assertSame(3, await $redis->zCard($set));
        self::assertSame(
            0,
            await $redis->zAdd($set, dict['adam' => 10.0], vec['NX']),
        );
        self::assertSame(3.0, await $redis->zScore($set, 'adam'));
        self::assertSame(
            0,
            await $redis->zAdd($set, dict['adam' => 10.0], vec['XX']),
        );
        self::assertSame(10.0, await $redis->zScore($set, 'adam'));
        self::assertSame(
            1,
            await $redis->zAdd($set, dict['adam' => 20.0], vec['XX', 'CH']),
        );
        await $redis->del($set);
    }

    public async function testItCountsMembersInSortedSet(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        await $redis->zAdd($set, dict['jeffrey' => 1.0, 'matt' => 10.0]);
        self::assertSame(1, await $redis->zCount($set, '1', '5'));
        self::assertSame(2, await $redis->zCount($set, '-inf', '+inf'));
        self::assertSame(2, await $redis->zCard($set));
        await $redis->del($set);
    }

    public async function testItIncrementsScoreOfSortedSet(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        await $redis->zAdd($set, dict['jeffrey' => 1.0]);
        self::assertSame(3.5, await $redis->zIncrBy($set, 2.5, 'jeffrey'));
        self::assertSame(3.5, await $redis->zScore($set, 'jeffrey'));
        await $redis->del($set);
    }

    public async function testItSetsKeyIfNotExists(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->set($this->k('name'), 'mohamed');
        self::assertFalse(await $redis->setnx($this->k('name'), 'taylor'));
        self::assertSame('mohamed', await $redis->get($this->k('name')));
        self::assertTrue(await $redis->setnx($this->k('boss'), 'taylor'));
        self::assertSame('taylor', await $redis->get($this->k('boss')));
        await $redis->del($this->k('name'), $this->k('boss'));
    }

    public async function testItSetsHashFieldIfNotExists(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $person = $this->k('person');
        await $redis->hSet($person, 'name', 'mohamed');
        self::assertFalse(await $redis->hSetNx($person, 'name', 'taylor'));
        self::assertSame('mohamed', await $redis->hGet($person, 'name'));
        self::assertTrue(await $redis->hSetNx($person, 'boss', 'taylor'));
        self::assertSame('taylor', await $redis->hGet($person, 'boss'));
        await $redis->del($person);
    }

    public async function testItCalculatesIntersectionOfSortedSetsAndStores(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($set1, $set2, $out) =
            tuple($this->k('set1'), $this->k('set2'), $this->k('output'));
        await $redis->zAdd(
            $set1,
            dict['jeffrey' => 1.0, 'matt' => 2.0, 'taylor' => 3.0],
        );
        await $redis->zAdd($set2, dict['jeffrey' => 2.0, 'matt' => 3.0]);
        self::assertSame(2, await $redis->zinterstore($out, vec[$set1, $set2]));
        self::assertSame(3.0, await $redis->zScore($out, 'jeffrey'));
        self::assertSame(5.0, await $redis->zScore($out, 'matt'));
        self::assertNull(await $redis->zScore($out, 'taylor'));
        await $redis->del($out);
        await $redis->zinterstore($out, vec[$set1, $set2], vec[2.0, 3.0]);
        self::assertSame(8.0, await $redis->zScore($out, 'jeffrey'));
        self::assertSame(13.0, await $redis->zScore($out, 'matt'));
        await $redis->del($out);
        await $redis->zinterstore($out, vec[$set1, $set2], null, 'max');
        self::assertSame(2.0, await $redis->zScore($out, 'jeffrey'));
        self::assertSame(3.0, await $redis->zScore($out, 'matt'));
        await $redis->del($set1, $set2, $out);
    }

    public async function testItCalculatesUnionOfSortedSetsAndStores(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($set1, $set2, $out) =
            tuple($this->k('set1'), $this->k('set2'), $this->k('output'));
        await $redis->zAdd(
            $set1,
            dict['jeffrey' => 1.0, 'matt' => 2.0, 'taylor' => 3.0],
        );
        await $redis->zAdd($set2, dict['jeffrey' => 2.0, 'matt' => 3.0]);
        self::assertSame(3, await $redis->zunionstore($out, vec[$set1, $set2]));
        self::assertSame(3.0, await $redis->zScore($out, 'jeffrey'));
        self::assertSame(5.0, await $redis->zScore($out, 'matt'));
        self::assertSame(3.0, await $redis->zScore($out, 'taylor'));
        await $redis->del($out);
        await $redis->zunionstore($out, vec[$set1, $set2], null, 'min');
        self::assertSame(1.0, await $redis->zScore($out, 'jeffrey'));
        self::assertSame(2.0, await $redis->zScore($out, 'matt'));
        await $redis->del($set1, $set2, $out);
    }

    public async function testItReturnsRangesInSortedSet(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        await $redis->zAdd(
            $set,
            dict['jeffrey' => 1.0, 'matt' => 5.0, 'taylor' => 10.0],
        );
        self::assertEquals(
            vec['jeffrey', 'matt'],
            await $redis->zRange($set, '0', '1'),
        );
        self::assertEquals(
            vec['jeffrey', '1', 'matt', '5', 'taylor', '10'],
            await $redis->zRange($set, '0', '-1', vec['WITHSCORES']),
        );
        self::assertEquals(
            vec['taylor', 'matt'],
            await $redis->zRevRange($set, 0, 1),
        );
        self::assertEquals(
            vec['jeffrey', 'matt'],
            await $redis->zRangeByScore($set, '0', '5'),
        );
        self::assertEquals(
            vec['matt'],
            await $redis->zRangeByScore(
                $set,
                '0',
                '10',
                vec['LIMIT', '1', '1'],
            ),
        );
        self::assertEquals(
            vec['taylor', 'matt'],
            await $redis->zRevRangeByScore($set, '10', '5'),
        );
        self::assertSame(1, await $redis->zRank($set, 'matt'));
        self::assertSame(0, await $redis->zRevRank($set, 'taylor'));
        self::assertNull(await $redis->zRank($set, 'nobody'));
        self::assertEquals(
            vec[1.0, null],
            await $redis->zMscore($set, 'jeffrey', 'nobody'),
        );
        self::assertEquals(dict['jeffrey' => 1.0], await $redis->zPopMin($set));
        self::assertEquals(dict['taylor' => 10.0], await $redis->zPopMax($set));
        await $redis->del($set);
    }

    public async function testItRemovesMembersInSortedSet(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        await $redis->zAdd(
            $set,
            dict[
                'jeffrey' => 1.0,
                'matt' => 5.0,
                'taylor' => 10.0,
                'adam' => 11.0,
            ],
        );
        self::assertSame(1, await $redis->zRem($set, 'jeffrey'));
        self::assertSame(2, await $redis->zRem($set, 'matt', 'adam', 'nobody'));
        self::assertSame(1, await $redis->zCard($set));
        await $redis->zAdd($set, dict['a' => 1.0, 'b' => 2.0, 'c' => 3.0]);
        self::assertSame(2, await $redis->zRemRangeByScore($set, '1', '2'));
        self::assertSame(1, await $redis->zRemRangeByRank($set, 0, 0));
        self::assertEquals(
            vec['taylor'],
            await $redis->zRange($set, '0', '-1'),
        );
        await $redis->del($set);
    }

    public async function testItSetsAndGetsMultipleHashFields(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $hash = $this->k('hash');
        self::assertTrue(
            await $redis->hMset(
                $hash,
                dict['name' => 'mohamed', 'hobby' => 'diving'],
            ),
        );
        self::assertEquals(
            dict['name' => 'mohamed', 'hobby' => 'diving'],
            await $redis->hGetAll($hash),
        );
        self::assertEquals(
            vec['mohamed', 'diving', null],
            await $redis->hMget($hash, vec['name', 'hobby', 'nothing']),
        );
        self::assertSame(2, await $redis->hLen($hash));
        self::assertTrue(await $redis->hExists($hash, 'name'));
        self::assertSame(5, await $redis->hIncrBy($hash, 'count', 5));
        self::assertSame(6.5, await $redis->hIncrByFloat($hash, 'count', 1.5));
        self::assertEquals(
            vec['name', 'hobby', 'count'],
            await $redis->hKeys($hash),
        );
        self::assertSame(1, await $redis->hDel($hash, 'count', 'nothing'));
        self::assertEquals(
            vec['mohamed', 'diving'],
            await $redis->hVals($hash),
        );
        await $redis->del($hash);
    }

    public async function testItGetsMultipleKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        await $redis->mset(dict[
            $this->k('one') => 'mohamed',
            $this->k('two') => 'taylor',
        ]);
        self::assertEquals(
            vec['mohamed', 'taylor', null],
            await $redis->mget(
                vec[$this->k('one'), $this->k('two'), $this->k('nothing')],
            ),
        );
        await $redis->del($this->k('one'), $this->k('two'));
    }

    public async function testItIncrementsAndAppendsStrings(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = $this->k('counter');
        self::assertSame(1, await $redis->incr($key));
        self::assertSame(6, await $redis->incrBy($key, 5));
        self::assertSame(4, await $redis->decr($key, 2));
        self::assertSame(3, await $redis->decrBy($key, 1));
        self::assertSame(4.5, await $redis->incrByFloat($key, 1.5));
        self::assertSame('4.5', await $redis->getset($key, 'abc'));
        self::assertSame(5, await $redis->append($key, 'de'));
        self::assertSame(5, await $redis->strlen($key));
        self::assertSame('bcd', await $redis->getRange($key, 1, 3));
        self::assertSame('abcde', await $redis->getDel($key));
        self::assertNull(await $redis->get($key));
    }

    public async function testItRunsEval(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = $redis->prefixed($this->k('name'));
        await $redis->eval(
            'redis.call("set", KEYS[1], ARGV[1])',
            1,
            $key,
            'mohamed',
        );
        self::assertSame('mohamed', await $redis->get($this->k('name')));
        self::assertSame(
            'mohamed',
            await $redis->eval('return redis.call("get", KEYS[1])', 1, $key),
        );
        $sha = await $redis->script('LOAD', 'return ARGV[1]');
        self::assertSame(
            'hello',
            await $redis->evalsha($sha as string, 0, 'hello'),
        );
        await $redis->del($this->k('name'));
    }

    public async function testItRunsRawCommand(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = $redis->prefixed($this->k('key'));
        self::assertSame('OK', await $redis->rawcommand('SET', $key, 'value'));
        self::assertSame('value', await $redis->get($this->k('key')));
        await $redis->del($this->k('key'));
    }

    public async function testItDispatchesQueryEvent(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $events = new \HH\Lib\Ref(vec[]);
        $dispatcher = new Dispatcher<RedisCommandEvent>();
        $dispatcher->listen(async $event ==> {
            $events->value[] = $event;
            return null;
        });
        $redis->setEventDispatcher($dispatcher);
        try {
            await $redis->get($this->k('foobar'));
        } finally {
            $redis->unsetEventDispatcher();
        }
        self::assertCount(1, $events->value);
        $event = $events->value[0];
        self::assertTrue($event is CommandExecuted);
        $event as CommandExecuted;
        self::assertSame('GET', $event->command);
        self::assertSame(
            vec[$redis->prefixed($this->k('foobar'))],
            $event->parameters,
        );
    }

    public async function testItScansForKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $initial = vec[$this->k('scan-a'), $this->k('scan-b')];
        foreach ($initial as $key)
            await $redis->set($key, 'test');
        $found = keyset[];
        $cursor = '0';
        do {
            list($cursor, $keys) = await $redis->scan(
                $cursor,
                $redis->prefixed($this->k('scan-*')),
                100,
            );
            foreach ($keys as $key)
                $found[] = $key;
        } while ($cursor !== '0');
        self::assertEquals(
            keyset(Vec\map($initial, $key ==> $redis->prefixed($key))),
            $found,
        );
        self::assertCount(2, await $redis->keys($this->k('scan-*')));
        await $redis->del($initial[0], $initial[1]);
    }

    public async function testItZscansHscansAndSscansForKeys(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $zset = $this->k('zset');
        await $redis->zAdd($zset, dict['jeffrey' => 1.0, 'matt' => 5.0]);
        list($cursor, $members) = await $redis->zscan($zset, '0', 'j*');
        self::assertSame('0', $cursor);
        self::assertEquals(dict['jeffrey' => 1.0], $members);
        $hash = $this->k('hash');
        await $redis->hSet($hash, 'name', 'mohamed', 'hobby', 'diving');
        list($cursor, $fields) = await $redis->hscan($hash, '0', null, 10);
        self::assertSame('0', $cursor);
        self::assertEquals(
            dict['hobby' => 'diving', 'name' => 'mohamed'],
            Dict\sort_by_key($fields),
        );
        $set = $this->k('set');
        await $redis->sAdd($set, 'name', 'hobby');
        list($cursor, $items) = await $redis->sscan($set, '0', 'n*');
        self::assertSame('0', $cursor);
        self::assertEquals(vec['name'], $items);
        await $redis->del($zset, $hash, $set);
    }

    public async function testItSPopsForKeys(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $set = $this->k('set');
        $members = vec['test:spop:1', 'test:spop:2', 'test:spop:3'];
        await $redis->sAddArray($set, $members);
        $one = await $redis->sPop($set);
        self::assertTrue(C\contains($members, $one));
        $rest = await $redis->sPop($set, 2) as vec<_>;
        self::assertCount(2, $rest);
        self::assertSame(0, await $redis->scard($set));
    }

    public async function testSetCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($a, $b, $out) =
            tuple($this->k('a'), $this->k('b'), $this->k('out'));
        self::assertSame(3, await $redis->sAdd($a, 'x', 'y', 'z'));
        await $redis->sAdd($b, 'y', 'z', 'w');
        self::assertTrue(await $redis->sismember($a, 'x'));
        self::assertEquals(
            vec[true, false],
            await $redis->sMisMember($a, 'x', 'w'),
        );
        self::assertEquals(vec['x'], await $redis->sDiff($a, $b));
        self::assertEquals(
            keyset['y', 'z'],
            keyset(await $redis->sInter($a, $b)),
        );
        self::assertSame(2, await $redis->sintercard(vec[$a, $b]));
        self::assertSame(1, await $redis->sintercard(vec[$a, $b], 1));
        self::assertSame(4, await $redis->sUnionStore($out, $a, $b));
        self::assertSame(
            keyset['w', 'x', 'y', 'z'],
            keyset(await $redis->sMembers($out)),
        );
        self::assertTrue(await $redis->sMove($a, $b, 'x'));
        self::assertSame(1, await $redis->srem($b, 'x'));
        await $redis->del($a, $b, $out);
    }

    public async function testListCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($list, $other) = tuple($this->k('list'), $this->k('other'));
        self::assertSame(2, await $redis->rPush($list, 'b', 'c'));
        self::assertSame(3, await $redis->lPush($list, 'a'));
        self::assertEquals(
            vec['a', 'b', 'c'],
            await $redis->lrange($list, 0, -1),
        );
        self::assertSame(3, await $redis->lLen($list));
        self::assertSame('b', await $redis->lindex($list, 1));
        self::assertSame(0, await $redis->lPos($list, 'a'));
        self::assertSame('a', await $redis->lPop($list));
        self::assertEquals(vec['c'], await $redis->rPop($list, 1));
        self::assertSame(
            'b',
            await $redis->lMove($list, $other, 'LEFT', 'RIGHT'),
        );
        self::assertSame(0, await $redis->lLen($list));
        await $redis->rPush($list, 'x', 'y', 'x');
        self::assertSame(2, await $redis->lrem($list, 0, 'x'));
        self::assertEquals(
            tuple($redis->prefixed($list), vec['y']),
            await $redis->lmpop(vec[$list, $other], 'LEFT'),
        );
        self::assertNull(await $redis->blPop(vec[$list], 0.1));
        self::assertEquals(
            vec[$redis->prefixed($other), 'b'],
            await $redis->blPop(vec[$list, $other], 0.1),
        );
        await $redis->del($list, $other);
    }

    public async function testGeoCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $geo = $this->k('geo');
        self::assertSame(
            2,
            await $redis->geoadd(
                $geo,
                13.361389,
                38.115556,
                'Palermo',
                '15.087269',
                '37.502669',
                'Catania',
            ),
        );
        $distance = await $redis->geodist($geo, 'Palermo', 'Catania', 'km');
        self::assertEqualsWithDelta(166.27, $distance ?? 0.0, 0.01);
        self::assertNull(await $redis->geodist($geo, 'Palermo', 'Nowhere'));
        $positions = await $redis->geopos($geo, 'Palermo', 'Nowhere');
        self::assertCount(2, $positions);
        self::assertEqualsWithDelta(
            13.361389,
            ($positions[0] as nonnull)[0],
            0.0001,
        );
        self::assertNull($positions[1]);
        self::assertEquals(
            vec['sqc8b49rny0'],
            await $redis->geohash($geo, 'Palermo'),
        );
        $nearest = await $redis->geosearch(
            $geo,
            vec['15', '37'],
            vec[200.0],
            'km',
            vec['ASC'],
        );
        self::assertEquals(vec['Catania', 'Palermo'], $nearest);
        await $redis->del($geo);
    }

    public async function testBitmapCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($a, $b, $out) =
            tuple($this->k('a'), $this->k('b'), $this->k('out'));
        self::assertSame(0, await $redis->setBit($a, 7, true));
        self::assertSame(1, await $redis->getBit($a, 7));
        self::assertSame(1, await $redis->bitcount($a));
        self::assertSame(7, await $redis->bitpos($a, true));
        await $redis->setBit($b, 6, true);
        self::assertSame(1, await $redis->bitop('OR', $out, $a, $b));
        self::assertSame(2, await $redis->bitcount($out));
        self::assertSame(1, await $redis->bitcount($out, 0, 6, true));
        await $redis->del($a, $b, $out);
    }

    public async function testStreamCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $stream = $this->k('stream');
        $first = (await $redis->xadd($stream, '*', dict['name' => 'mohamed']))
            as nonnull;
        $second = (await $redis->xadd($stream, '*', dict['name' => 'taylor']))
            as nonnull;
        self::assertSame(2, await $redis->xlen($stream));
        self::assertEquals(
            dict[
                $first => dict['name' => 'mohamed'],
                $second => dict['name' => 'taylor'],
            ],
            await $redis->xrange($stream, '-', '+'),
        );
        self::assertEquals(
            vec[$second],
            Vec\keys(await $redis->xrevrange($stream, '+', '-', 1)),
        );
        self::assertEquals(
            dict[
                $redis->prefixed($stream) => dict[
                    $second => dict['name' => 'taylor'],
                ],
            ],
            await $redis->xread(dict[$stream => $first]),
        );
        self::assertSame(
            'OK',
            await $redis->xgroup('CREATE', $stream, 'workers', '0'),
        );
        $read = await $redis->xreadgroup(
            'workers',
            'alice',
            dict[$stream => '>'],
            1,
            -1,
        );
        self::assertEquals(
            vec[$first],
            Vec\keys(($read as nonnull)[$redis->prefixed($stream)]),
        );
        self::assertSame(
            1,
            await $redis->xack($stream, 'workers', vec[$first]),
        );
        self::assertSame(1, await $redis->xtrim($stream, '1'));
        self::assertSame(1, await $redis->xdel($stream, vec[$second]));
        await $redis->del($stream);
    }

    public async function testHashFieldExpiry(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $info = await $redis->info('server');
        $version = Vec\map(
            Str\split($info['redis_version'] ?? '0.0', '.'),
            $part ==> (int)$part,
        );
        // HEXPIRE needs Redis 7.4.
        if (($version[0] ?? 0) * 100 + ($version[1] ?? 0) < 704) return;
        $hash = $this->k('hash');
        await $redis->hSet($hash, 'a', '1', 'b', '2');
        self::assertEquals(
            vec[1, -2],
            await $redis->hexpire($hash, 100, vec['a', 'missing']),
        );
        $ttls = await $redis->httl($hash, vec['a', 'b']);
        self::assertGreaterThan(0, $ttls[0]);
        self::assertSame(-1, $ttls[1]);
        self::assertEquals(vec[1], await $redis->hpersist($hash, vec['a']));
        await $redis->del($hash);
    }

    public async function testKeyAndServerCommands(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        list($a, $b) = tuple($this->k('a'), $this->k('b'));
        await $redis->set($a, 'value');
        self::assertSame('string', await $redis->type($a));
        self::assertTrue(await $redis->copy($a, $b));
        self::assertSame('value', await $redis->get($b));
        self::assertSame(2, await $redis->touch($a, $b));
        $dump = await $redis->dump($a);
        self::assertSame(1, await $redis->unlink($a));
        await $redis->restore($a, 0, $dump as string);
        self::assertSame('value', await $redis->get($a));
        self::assertSame('PONG', await $redis->ping());
        self::assertSame('hi', await $redis->ping('hi'));
        self::assertSame('hello', await $redis->echo('hello'));
        self::assertGreaterThanOrEqual(2, await $redis->dbSize());
        self::assertCount(2, await $redis->time());
        self::assertArrayHasKey('redis_version', await $redis->info());
        self::assertSame(
            1,
            await $redis->pfadd($this->k('hll'), vec['x', 'y']),
        );
        self::assertSame(2, await $redis->pfcount(vec[$this->k('hll')]));
        await $redis->del($a, $b, $this->k('hll'));
    }

    private function redis(): ?Connection {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return null;
        return \App\redis();
    }
}

<<__EntryPoint>>
async function laravel_redis_connection_test(): Awaitable<void> {
    await (new RedisConnectionTest())->run();
}
