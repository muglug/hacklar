namespace Hacklar\Test\Laravel\Hashing;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Hashing\{
    Argon2IdHasher,
    ArgonHasher,
    BcryptHasher,
    HashManager,
};

/**
 * Port of laravel/framework tests/Hashing/HasherTest.php.
 *
 * HHVM's password_hash has no Argon2 support, so testBasicArgon2iHashing
 * and testBasicArgon2idHashing assert that make() throws Laravel's
 * "Argon2 hashing not supported." instead of hashing, and
 * testBasicBcryptVerification checks a fixed argon2i hash rather than
 * making one.
 */
final class HasherTest extends TestCase {
    private ?HashManager $hashManager = null;

    <<__Override>>
    protected function setUp(): void {
        $container = new Container();
        $container->instance<Config>(new Config());
        $this->hashManager = new HashManager($container);
    }

    private function manager(): HashManager {
        return $this->hashManager as nonnull;
    }

    public function testEmptyHashedValueReturnsFalse(): void {
        self::assertFalse((new BcryptHasher())->check('password', ''));
        self::assertFalse((new ArgonHasher())->check('password', ''));
        self::assertFalse((new Argon2IdHasher())->check('password', ''));
    }

    public function testNullHashedValueReturnsFalse(): void {
        self::assertFalse((new BcryptHasher())->check('password', null));
        self::assertFalse((new ArgonHasher())->check('password', null));
        self::assertFalse((new Argon2IdHasher())->check('password', null));
    }

    public function testBasicBcryptHashing(): void {
        $hasher = new BcryptHasher();
        $value = $hasher->make('password');
        self::assertFalse('password' === $value);
        self::assertTrue($hasher->check('password', $value));
        self::assertFalse($hasher->needsRehash($value));
        self::assertTrue($hasher->needsRehash($value, dict['rounds' => 1]));
        $info = \password_get_info($value);
        self::assertSame('bcrypt', $info['algoName'] ?? null);
        $cost = (($info['options'] ?? null) as KeyedContainer<_, _>)['cost']
            as int;
        self::assertTrue($cost >= 12);
        self::assertTrue($this->manager()->isHashed($value));
    }

    public function testBcryptValueTooLong(): void {
        $hasher = new BcryptHasher(dict['limit' => 72]);
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $hasher->make(Str\repeat('a', 73)),
        );
    }

    public function testBasicArgon2iHashing(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new ArgonHasher())->make('password'),
        );
    }

    public function testBasicArgon2idHashing(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new Argon2IdHasher())->make('password'),
        );
    }

    public function testBasicBcryptVerification(): void {
        $argonHashed =
            '$argon2i$v=19$m=65536,t=4,p=1$c29tZXNhbHQ$RdescudvJCsgt3ub+b+dWRWJTmaaJObG';
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new BcryptHasher(dict['verify' => true]))
                ->check('password', $argonHashed),
        );
    }

    public function testBasicArgon2iVerification(): void {
        $bcryptHashed =
            (new BcryptHasher(dict['verify' => true]))->make('password');
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new ArgonHasher(dict['verify' => true]))
                ->check('password', $bcryptHashed),
        );
    }

    public function testBasicArgon2idVerification(): void {
        $bcryptHashed =
            (new BcryptHasher(dict['verify' => true]))->make('password');
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new Argon2IdHasher(dict['verify' => true]))
                ->check('password', $bcryptHashed),
        );
    }

    public function testIsHashedWithNonHashedValue(): void {
        self::assertFalse($this->manager()->isHashed('foo'));
    }

    public function testBasicBcryptNotSupported(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new BcryptHasher(dict['rounds' => 0]))->make('password'),
        );
    }

    public function testBasicArgon2iNotSupported(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new ArgonHasher(dict['time' => 0]))->make('password'),
        );
    }

    public function testBasicArgon2idNotSupported(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new Argon2IdHasher(dict['time' => 0]))->make('password'),
        );
    }

    public function testManagerResolvesConfiguredDriver(): void {
        $container = new Container();
        $container->instance<Config>(new Config(dict[
            'hashing' => dict[
                'driver' => 'argon2id',
                'argon' => dict['memory' => 2048],
            ],
        ]));
        $manager = new HashManager($container);
        self::assertTrue($manager->driver() is Argon2IdHasher);
        self::assertTrue($manager->driver('bcrypt') is BcryptHasher);
        self::assertTrue($this->manager()->driver() is BcryptHasher);
    }
}

<<__EntryPoint>>
async function laravel_hashing_hasher_test(): Awaitable<void> {
    await (new HasherTest())->run();
}
