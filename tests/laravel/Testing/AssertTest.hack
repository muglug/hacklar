namespace Hacklar\Test\Laravel\Testing;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Testing\Assert;
use type Illuminate\Testing\Exceptions\InvalidArgumentException;

/**
 * Port of laravel/framework tests/Testing/AssertTest.php.
 *
 * PHPUnit's ExpectationFailedException is AssertionFailedError here, and
 * the subsets and arrays are dicts of stdClass objects.
 */
final class AssertTest extends TestCase {
    public function testArraySubset(): void {
        Assert::assertArraySubset(
            dict['string' => 'string', 'object' => new \stdClass()],
            dict['int' => 1, 'string' => 'string', 'object' => new \stdClass()],
        );
    }

    public function testArraySubsetMayFail(): void {
        self::assertThrows(
            AssertionFailedError::class,
            () ==> Assert::assertArraySubset(
                dict[
                    'int' => 2,
                    'string' => 'string',
                    'object' => new \stdClass(),
                ],
                dict[
                    'int' => 1,
                    'string' => 'string',
                    'object' => new \stdClass(),
                ],
            ),
        );
    }

    public function testArraySubsetWithStrict(): void {
        $object = new \stdClass();
        Assert::assertArraySubset(
            dict['string' => 'string', 'object' => $object],
            dict['int' => 1, 'string' => 'string', 'object' => $object],
            true,
        );
    }

    public function testArraySubsetWithStrictMayFail(): void {
        self::assertThrows(
            AssertionFailedError::class,
            () ==> Assert::assertArraySubset(
                dict['string' => 'string', 'object' => new \stdClass()],
                dict[
                    'int' => 1,
                    'string' => 'string',
                    'object' => new \stdClass(),
                ],
                true,
            ),
        );
    }

    public function testArraySubsetMayFailIfArrayIsNotArray(): void {
        self::assertThrows(
            InvalidArgumentException::class,
            () ==> Assert::assertArraySubset(
                'string',
                dict[
                    'int' => 1,
                    'string' => 'string',
                    'object' => new \stdClass(),
                ],
            ),
            'Argument #1 of Illuminate\Testing\Assert::assertArraySubset() must be an array or ArrayAccess',
        );
    }

    public function testArraySubsetMayFailIfSubsetIsNotArray(): void {
        self::assertThrows(
            InvalidArgumentException::class,
            () ==> Assert::assertArraySubset(
                dict['string' => 'string', 'object' => new \stdClass()],
                'string',
            ),
            'Argument #2 of Illuminate\Testing\Assert::assertArraySubset() must be an array or ArrayAccess',
        );
    }
}

<<__EntryPoint>>
async function laravel_testing_assert_test(): Awaitable<void> {
    await (new AssertTest())->run();
}
