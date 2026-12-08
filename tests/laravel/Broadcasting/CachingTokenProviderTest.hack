namespace Hacklar\Test\Laravel\Broadcasting;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Broadcasting\MercureTokenProvider;
use type Illuminate\Broadcasting\Mercure\CachingTokenProvider;

/**
 * Port of laravel/framework tests/Broadcasting/CachingTokenProviderTest.php.
 * The token provider interface is HackCompat\Broadcasting\
 * MercureTokenProvider, Symfony Mercure's TokenProviderInterface.
 * Nothing is left out.
 */
final class CachingTokenProviderTest extends TestCase {
    public function testItMintsOnceWhileTheTokenIsFresh(): void {
        $provider = new CachingTokenProvider(new CountingTokenProvider(
            self::tokenWithClaims(dict['exp' => \time() + 3600]),
        ));

        $first = $provider->getJwt();

        self::assertSame($first, $provider->getJwt());
        self::assertSame($first, $provider->getJwt());
    }

    public function testItReMintsOnceTheTokenNearsItsExpiry(): void {
        $inner = new CountingTokenProvider(
            self::tokenWithClaims(dict['exp' => \time() + 10]),
        );

        $provider = new CachingTokenProvider($inner, 30);

        $provider->getJwt();
        $provider->getJwt();

        self::assertSame(2, $inner->calls);
    }

    public function testATokenWithoutExpIsCachedForever(): void {
        $inner = new CountingTokenProvider(
            self::tokenWithClaims(dict['sub' => 'app']),
        );

        $provider = new CachingTokenProvider($inner);

        $provider->getJwt();
        $provider->getJwt();

        self::assertSame(1, $inner->calls);
    }

    private static function tokenWithClaims(
        dict<string, mixed> $claims,
    ): string {
        $encode = (mixed $data) ==> \HH\Lib\Str\trim_right(
            (string)\strtr(
                \base64_encode((string)\json_encode($data)),
                '+/',
                '-_',
            ),
            '=',
        );

        return $encode(dict['alg' => 'none']).'.'.$encode($claims).'.';
    }
}

final class CountingTokenProvider implements MercureTokenProvider {
    public int $calls = 0;

    public function __construct(protected string $jwt) {}

    public function getJwt(): string {
        $this->calls++;

        return $this->jwt;
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_caching_token_provider_test(
): Awaitable<void> {
    await (new CachingTokenProviderTest())->run();
}
