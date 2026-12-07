namespace Hacklar\Test\Laravel\Cache;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\Limit;

/**
 * Port of laravel/framework tests/Cache/RateLimiterTest.php.
 *
 * testRegisterNamedRateLimiter reads the private limiters property by
 * reflection; this checks the same names through limiter() instead.
 * Left out: the 'uses UnitEnum' data set — Hack enums always have values.
 * Left out: testMacroable — macros rely on __call.
 */
final class RateLimiterTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return Vec\concat(
            Vec\map(
                vec[
                    tuple(
                        'uses BackedEnum',
                        BackedEnumNamedRateLimiter::API,
                        'api',
                    ),
                    tuple('uses normal string', 'yolo', 'yolo'),
                    tuple('uses int', 100, '100'),
                ],
                $case ==> tuple(
                    'testRegisterNamedRateLimiter with '.$case[0],
                    () ==>
                        $this->testRegisterNamedRateLimiter($case[1], $case[2]),
                ),
            ),
            vec[
                tuple(
                    'testShouldUseOriginKeyAsPrefixWhenMultipleLimiterWithSameKey',
                    () ==> $this
                        ->testShouldUseOriginKeyAsPrefixWhenMultipleLimiterWithSameKey(),
                ),
            ],
        );
    }

    public async function testRegisterNamedRateLimiter(
        arraykey $name,
        string $expected,
    ): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());
        $rateLimiter->for($name, (mixed ...$_args) ==> Limit::perMinute(100));

        self::assertTrue($rateLimiter->limiter($expected) is nonnull);
        self::assertTrue($rateLimiter->limiter($name) is nonnull);
    }

    public async function testShouldUseOriginKeyAsPrefixWhenMultipleLimiterWithSameKey(
    ): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());

        $rateLimiter->for('user_limiter', (mixed ...$args) ==> {
            $userId = $args[0] as string;
            return vec[
                Limit::perSecond(3)->by($userId),
                Limit::perMinute(5)->by($userId),
            ];
        });

        $limiter = $rateLimiter->limiter('user_limiter') as nonnull;
        $limiterForUser1 = $limiter('123') as vec<_>;
        $limiterForUser2 = $limiter('456') as vec<_>;

        for ($i = 0; $i < 3; $i++) {
            self::assertFalse(await $rateLimiter->tooManyAttempts(
                (string)$limiterForUser1[0]->key,
                $limiterForUser1[0]->maxAttempts,
            ));
            self::assertFalse(await $rateLimiter->tooManyAttempts(
                (string)$limiterForUser2[0]->key,
                $limiterForUser2[0]->maxAttempts,
            ));

            await $rateLimiter->hit(
                (string)$limiterForUser1[0]->key,
                $limiterForUser1[0]->decaySeconds,
            );
            await $rateLimiter->hit(
                (string)$limiterForUser2[0]->key,
                $limiterForUser2[0]->decaySeconds,
            );
        }

        self::assertFalse(
            $limiterForUser1[0]->key === $limiterForUser2[0]->key,
        );
        self::assertFalse(
            $limiterForUser1[1]->key === $limiterForUser2[1]->key,
        );
    }
}

enum BackedEnumNamedRateLimiter: string {
    API = 'api';
}

<<__EntryPoint>>
async function laravel_cache_rate_limiter_test(): Awaitable<void> {
    await (new RateLimiterTest())->run();
}
