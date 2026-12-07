namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\ArrayStore;

/**
 * Port of laravel/framework tests/Cache/CacheTaggedCacheTest.php.
 *
 * Repository methods are async, so each call is awaited. get() with an
 * array of keys is many(), and a key listed without a default is mapped
 * to null in the many() dict. The key enum is a Hack enum declared
 * `as string`, which passes as its value.
 *
 * Nothing is left out.
 */
final class CacheTaggedCacheTest extends TestCase {
    public async function testCacheCanBeSavedWithMultipleTags(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $tags = vec['bop', 'zap'];
        await $store->tags($tags)->put('foo', 'bar', 10);
        self::assertSame('bar', await $store->tags($tags)->get('foo'));
    }

    public async function testCacheCanBeSetWithDatetimeArgument(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $tags = vec['bop', 'zap'];
        $duration = new \DateTime();
        $duration->add(new \DateInterval('PT10M'));
        await $store->tags($tags)->put('foo', 'bar', $duration);
        self::assertSame('bar', await $store->tags($tags)->get('foo'));
    }

    public async function testCacheSavedWithMultipleTagsCanBeFlushed(
    ): Awaitable<void> {
        $store = new ArrayStore();
        $tags1 = vec['bop', 'zap'];
        await $store->tags($tags1)->put('foo', 'bar', 10);
        $tags2 = vec['bam', 'pow'];
        await $store->tags($tags2)->put('foo', 'bar', 10);
        await $store->tags('zap')->flush();
        self::assertNull(await $store->tags($tags1)->get('foo'));
        self::assertSame('bar', await $store->tags($tags2)->get('foo'));
    }

    public async function testTagsWithStringArgument(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->tags('bop')->put('foo', 'bar', 10);
        self::assertSame('bar', await $store->tags('bop')->get('foo'));
    }

    public async function testWithIncrement(): Awaitable<void> {
        $store = new ArrayStore();
        $taggableStore = $store->tags('bop');

        await $taggableStore->put('foo', 5, 10);

        $value = await $taggableStore->increment('foo');
        self::assertSame(6, $value);

        $value = await $taggableStore->increment('foo');
        self::assertSame(7, $value);

        $value = await $taggableStore->increment('foo', 3);
        self::assertSame(10, $value);

        $value = await $taggableStore->increment('foo', -2);
        self::assertSame(8, $value);

        $value = await $taggableStore->increment('x');
        self::assertSame(1, $value);

        $value = await $taggableStore->increment('y', 10);
        self::assertSame(10, $value);
    }

    public async function testWithDecrement(): Awaitable<void> {
        $store = new ArrayStore();
        $taggableStore = $store->tags('bop');

        await $taggableStore->put('foo', 50, 10);

        $value = await $taggableStore->decrement('foo');
        self::assertSame(49, $value);

        $value = await $taggableStore->decrement('foo');
        self::assertSame(48, $value);

        $value = await $taggableStore->decrement('foo', 3);
        self::assertSame(45, $value);

        $value = await $taggableStore->decrement('foo', -2);
        self::assertSame(47, $value);

        $value = await $taggableStore->decrement('x');
        self::assertSame(-1, $value);

        $value = await $taggableStore->decrement('y', 10);
        self::assertSame(-10, $value);
    }

    public async function testMany(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->many(vec['a', 'e', 'b', 'd', 'c']);
        self::assertSame(
            dict[
                'a' => 'apple',
                'e' => null,
                'b' => 'banana',
                'd' => null,
                'c' => 'orange',
            ],
            $values,
        );
    }

    public async function testManyWithDefaultValues(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->many(dict[
                'a' => 147,
                'e' => 547,
                'b' => 'hello world!',
                'x' => 'hello world!',
                'd' => null,
                'c' => null,
            ]);
        self::assertSame(
            dict[
                'a' => 'apple',
                'e' => 547,
                'b' => 'banana',
                'x' => 'hello world!',
                'd' => null,
                'c' => 'orange',
            ],
            $values,
        );
    }

    public async function testManyWithEnumKeys(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->many(vec[
                TestTaggedCacheKey::A,
                TestTaggedCacheKey::E,
                TestTaggedCacheKey::B,
            ]);
        self::assertSame(
            dict['a' => 'apple', 'e' => null, 'b' => 'banana'],
            $values,
        );
    }

    public async function testManyWithEnumKeysAndDefaultValues(
    ): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->many(dict[
                'e' => 547,
                'x' => 'hello world!',
                TestTaggedCacheKey::A => null,
                TestTaggedCacheKey::D => null,
            ]);
        self::assertSame(
            dict[
                'e' => 547,
                'x' => 'hello world!',
                'a' => 'apple',
                'd' => null,
            ],
            $values,
        );
    }

    public async function testGetWithArrayOfEnumKeys(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->many(vec[TestTaggedCacheKey::A, TestTaggedCacheKey::E]);
        self::assertSame(dict['a' => 'apple', 'e' => null], $values);
    }

    public async function testGetMultiple(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit'])
            ->getMultiple(vec['a', 'e', 'b', 'd', 'c']);
        self::assertSame(
            dict[
                'a' => 'apple',
                'e' => null,
                'b' => 'banana',
                'd' => null,
                'c' => 'orange',
            ],
            $values,
        );

        $values = await $store->tags(vec['fruit', 'color'])
            ->getMultiple(vec['a', 'e', 'b', 'd', 'c']);
        self::assertSame(
            dict[
                'a' => 'red',
                'e' => 'blue',
                'b' => null,
                'd' => 'yellow',
                'c' => null,
            ],
            $values,
        );
    }

    public async function testGetMultipleWithDefaultValue(): Awaitable<void> {
        $store = await $this->getTestCacheStoreWithTagValues();

        $values = await $store->tags(vec['fruit', 'color'])
            ->getMultiple(vec['a', 'e', 'b', 'd', 'c'], 547);
        self::assertSame(
            dict[
                'a' => 'red',
                'e' => 'blue',
                'b' => 547,
                'd' => 'yellow',
                'c' => 547,
            ],
            $values,
        );
    }

    public async function testTagsWithIncrementCanBeFlushed(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->tags('bop')->increment('foo', 5);
        self::assertEquals(5, await $store->tags('bop')->get('foo'));
        await $store->tags('bop')->flush();
        self::assertNull(await $store->tags('bop')->get('foo'));
    }

    public async function testTagsWithDecrementCanBeFlushed(): Awaitable<void> {
        $store = new ArrayStore();
        await $store->tags('bop')->decrement('foo', 5);
        self::assertEquals(-5, await $store->tags('bop')->get('foo'));
        await $store->tags('bop')->flush();
        self::assertNull(await $store->tags('bop')->get('foo'));
    }

    public async function testTagsCacheForever(): Awaitable<void> {
        $store = new ArrayStore();
        $tags = vec['bop', 'zap'];
        await $store->tags($tags)->forever('foo', 'bar');
        self::assertSame('bar', await $store->tags($tags)->get('foo'));
    }

    private async function getTestCacheStoreWithTagValues(
    ): Awaitable<ArrayStore> {
        $store = new ArrayStore();

        $tags = vec['fruit'];
        await $store->tags($tags)->put('a', 'apple', 10);
        await $store->tags($tags)->put('b', 'banana', 10);
        await $store->tags($tags)->put('c', 'orange', 10);

        $tags = vec['fruit', 'color'];
        await $store->tags($tags)
            ->putMany(dict['a' => 'red', 'd' => 'yellow', 'e' => 'blue'], 10);

        $tags = vec['sizes', 'shirt'];
        await $store->tags($tags)
            ->putMany(
                dict['a' => 'small', 'b' => 'medium', 'c' => 'large'],
                10,
            );

        return $store;
    }
}

enum TestTaggedCacheKey: string as string {
    A = 'a';
    B = 'b';
    D = 'd';
    E = 'e';
}

<<__EntryPoint>>
async function laravel_cache_cache_tagged_cache_test(): Awaitable<void> {
    await (new CacheTaggedCacheTest())->run();
}
