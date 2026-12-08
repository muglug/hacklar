namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\Limiters\LimiterTimeoutException;
use type Illuminate\Cache\Repository;

/**
 * Port of laravel/framework tests/Integration/Cache/CacheFunnelTestCase.php,
 * the shared cases of the funnel tests. Each subclass gives the repository;
 * the callbacks are async and then() is awaited. Locks are released before
 * and after each test, as upstream.
 */
abstract class CacheFunnelTestCase extends TestCase {
    abstract protected function cache(): Repository;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        try {
            await $this->releaseFunnelLocks();
        } catch (\Throwable $_) {
        }
        try {
            await parent::runTest($test);
        } finally {
            try {
                await $this->releaseFunnelLocks();
            } catch (\Throwable $_) {
            }
        }
    }

    public async function testFunnelBasicHappyPath(): Awaitable<void> {
        $result = await $this->cache()
            ->funnel('test')
            ->limit(2)
            ->releaseAfter(60)
            ->block(0)
            ->then(async () ==> 'hello');

        self::assertSame('hello', $result);
    }

    public async function testFunnelReleasesLockAfterCallback(
    ): Awaitable<void> {
        for ($i = 0; $i < 5; $i++) {
            $result = await $this->cache()
                ->funnel('test')
                ->limit(1)
                ->releaseAfter(60)
                ->block(0)
                ->then(async () ==> 'ok');

            self::assertSame('ok', $result);
        }
    }

    public async function testFunnelLockReleasedOnException(): Awaitable<void> {
        try {
            await $this->cache()
                ->funnel('test')
                ->limit(1)
                ->releaseAfter(60)
                ->block(0)
                ->then(async (): Awaitable<string> ==> {
                    throw new \Exception('fail');
                });
        } catch (\Exception $_) {
        }

        $result = await $this->cache()
            ->funnel('test')
            ->limit(1)
            ->releaseAfter(60)
            ->block(0)
            ->then(async () ==> 'recovered');

        self::assertSame('recovered', $result);
    }

    public async function testFunnelTimeoutExceptionWithoutFailureCallback(
    ): Awaitable<void> {
        await $this->cache()->lock('test1', 60)->acquire();
        await $this->cache()->lock('test2', 60)->acquire();

        await self::assertThrowsAsync(
            LimiterTimeoutException::class,
            async () ==> {
                await $this->cache()
                    ->funnel('test')
                    ->limit(2)
                    ->releaseAfter(60)
                    ->block(0)
                    ->then(async () ==> 'should not run');
            },
        );
    }

    public async function testFunnelFailureCallbackReceivesException(
    ): Awaitable<void> {
        await $this->cache()->lock('test1', 60)->acquire();
        await $this->cache()->lock('test2', 60)->acquire();

        $result = await $this->cache()
            ->funnel('test')
            ->limit(2)
            ->releaseAfter(60)
            ->block(0)
            ->then(
                async () ==> 'should not run',
                async ($e) ==> {
                    self::assertInstanceOf(LimiterTimeoutException::class, $e);
                    return 'failed';
                },
            );

        self::assertSame('failed', $result);
    }

    public async function testFunnelIndependentKeys(): Awaitable<void> {
        await $this->cache()->lock('key-a1', 60)->acquire();

        $result = await $this->cache()
            ->funnel('key-b')
            ->limit(1)
            ->releaseAfter(60)
            ->block(0)
            ->then(async () ==> 'key-b-ok');

        self::assertSame('key-b-ok', $result);
    }

    protected async function releaseFunnelLocks(): Awaitable<void> {
        await $this->cache()->lock('test1')->forceRelease();
        await $this->cache()->lock('test2')->forceRelease();
        await $this->cache()->lock('key-a1')->forceRelease();
        await $this->cache()->lock('key-b1')->forceRelease();
    }
}
