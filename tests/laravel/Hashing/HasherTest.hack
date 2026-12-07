namespace Hacklar\Test\Laravel\Hashing;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Hashing\BcryptHasher;

/**
 * Port of laravel/framework tests/Hashing/HasherTest.php, bcrypt cases.
 *
 * testBasicBcryptVerification checks a fixed argon2i hash, since no Argon
 * hasher exists here to make one.
 * Left out: the ArgonHasher and Argon2IdHasher halves and tests
 * (testBasicArgon2iHashing, testBasicArgon2idHashing, their Verification
 * and NotSupported tests) — only the bcrypt driver is ported.
 * Left out: the HashManager::isHashed assertions and
 * testIsHashedWithNonHashedValue — there is no HashManager.
 */
final class HasherTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testEmptyHashedValueReturnsFalse',
                async () ==> $this->testEmptyHashedValueReturnsFalse(),
            ),
            tuple(
                'testNullHashedValueReturnsFalse',
                async () ==> $this->testNullHashedValueReturnsFalse(),
            ),
            tuple(
                'testBasicBcryptHashing',
                async () ==> $this->testBasicBcryptHashing(),
            ),
            tuple(
                'testBcryptValueTooLong',
                async () ==> $this->testBcryptValueTooLong(),
            ),
            tuple(
                'testBasicBcryptVerification',
                async () ==> $this->testBasicBcryptVerification(),
            ),
            tuple(
                'testBasicBcryptNotSupported',
                async () ==> $this->testBasicBcryptNotSupported(),
            ),
        ];
    }

    public function testEmptyHashedValueReturnsFalse(): void {
        self::assertFalse((new BcryptHasher())->check('password', ''));
    }

    public function testNullHashedValueReturnsFalse(): void {
        self::assertFalse((new BcryptHasher())->check('password', null));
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
    }

    public function testBcryptValueTooLong(): void {
        $hasher = new BcryptHasher(dict['limit' => 72]);
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $hasher->make(Str\repeat('a', 73)),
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

    public function testBasicBcryptNotSupported(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> (new BcryptHasher(dict['rounds' => 0]))->make('password'),
        );
    }
}

<<__EntryPoint>>
async function laravel_hashing_hasher_test(): Awaitable<void> {
    await (new HasherTest())->run();
}
