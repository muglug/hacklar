namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\{PseudoRandom, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{Once, Onceable};

/**
 * Port of laravel/framework tests/Support/OnceTest.php.
 *
 * Laravel's once() helper hashes the call site from the backtrace and
 * reads the closure's used variables by reflection; Hack has neither, so
 * each call builds its Onceable with an explicit hash (the call site, plus
 * any scalar the callback uses), the object the result belongs to, and the
 * objects the callback uses. Once::value() takes the result type as an
 * explicit type argument, which it checks the memoized result against.
 * mt_rand is PseudoRandom\int.
 * Left out, as they test how the backtrace hash is formed:
 * testNotMemoizedWhenObjectIsGarbageCollected (results hold their object
 * until flush()), testInvokables, testFirstClassCallableSyntax,
 * testFirstClassCallableSyntaxWithArraySyntax,
 * testMemoizationWhenOnceIsWithinClosure, testMemoizationWithinEvals,
 * testMemoizationOnSameLine,
 * testResultIsDifferentWhenCalledFromDifferentClosures,
 * testResultIsMemoizedWhenCalledFromMethodsWithSameName,
 * testGlobalClosures and testExtendedStaticClassOnceCalls.
 */
final class OnceTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Once::enable();
        Once::flush();
    }

    public function testResultMemoization(): void {
        $instance = new MyClass();

        $first = $instance->rand();
        $second = $instance->rand();

        self::assertSame($first, $second);
    }

    public function testCallableIsCalledOnce(): void {
        $instance = new OnceCounter();

        $first = $instance->increment();
        $second = $instance->increment();

        self::assertSame(1, $first);
        self::assertSame(1, $second);
        self::assertSame(1, $instance->count);
    }

    public function testFlush(): void {
        $instance = new MyClass();

        $first = $instance->rand();

        Once::flush();

        $second = $instance->rand();

        self::assertNotSame($first, $second);

        Once::disable();
        Once::flush();

        $first = $instance->rand();
        $second = $instance->rand();

        self::assertNotSame($first, $second);
    }

    public function testIsNotMemoizedWhenCallableUsesChanges(): void {
        $instance = new MyClass();

        $first = $instance->letterRand('a');
        $second = $instance->letterRand('b');

        self::assertNotSame($first, $second);

        $first = $instance->letterRand('a');
        $second = $instance->letterRand('a');

        self::assertSame($first, $second);
    }

    public function testIsNotMemoizedWhenObjectIdIsReused(): void {
        $instance = new MyClass();

        $names = Vec\map(Vec\range(1, 10), $i ==> 'user '.$i);

        $results = vec[];

        foreach ($names as $name) {
            $user = new OnceUser($name);

            $results[] = $instance->name($user);
        }

        self::assertSame($names, $results);
    }

    public function testUsageOfThis(): void {
        $instance = new MyClass();

        $first = $instance->callRand();
        $second = $instance->callRand();

        self::assertSame($first, $second);
    }

    public function testStaticMemoization(): void {
        $first = MyClass::staticRand();
        $second = MyClass::staticRand();

        self::assertSame($first, $second);
    }

    public function testMemoizationOnGlobalFunctions(): void {
        $first = once_my_rand();
        $second = once_my_rand();

        self::assertSame($first, $second);
    }

    public function testDisable(): void {
        Once::disable();

        $first = once_my_rand();
        $second = once_my_rand();

        self::assertNotSame($first, $second);
    }

    public function testTemporaryDisable(): void {
        $first = once_my_rand();
        $second = once_my_rand();

        Once::disable();

        $third = once_my_rand();

        Once::enable();

        $fourth = once_my_rand();

        self::assertSame($first, $second);
        self::assertNotSame($first, $third);
        self::assertSame($first, $fourth);
    }

    public function testRecursiveOnceCalls(): void {
        $instance = new MyClass();

        $first = $instance->recursiveRand();
        $second = $instance->recursiveRand();

        self::assertSame($first, $second);
    }

    public function testMemoizationNullValues(): void {
        $instance = new OnceCounter();

        self::assertSame($instance->null(), $instance->null());
        self::assertSame(1, $instance->i);
    }

    public function testDifferentObjectsDoNotShareResults(): void {
        $first = (new MyClass())->rand();
        $second = (new MyClass())->rand();

        self::assertNotSame($first, $second);
    }
}

function once_rand(): int {
    return PseudoRandom\int(1, \PHP_INT_MAX);
}

function once_my_rand(): int {
    return Once::instance()->value<int>(
        new Onceable('once_my_rand', null, () ==> once_rand()),
    );
}

final class MyClass {
    public function rand(): int {
        return Once::instance()->value<int>(
            new Onceable(__CLASS__.'@rand', $this, () ==> once_rand()),
        );
    }

    public static function staticRand(): int {
        return Once::instance()->value<int>(
            new Onceable(__CLASS__.'@staticRand', null, () ==> once_rand()),
        );
    }

    public function callRand(): int {
        return Once::instance()->value<int>(
            new Onceable(__CLASS__.'@callRand', $this, () ==> $this->rand()),
        );
    }

    public function letterRand(string $letter): string {
        return Once::instance()->value<string>(new Onceable(
            __CLASS__.'@letterRand:'.$letter,
            $this,
            () ==> $letter.once_rand(),
        ));
    }

    public function name(OnceUser $user): string {
        return Once::instance()->value<string>(new Onceable(
            __CLASS__.'@name',
            $this,
            () ==> $user->name,
            vec[$user],
        ));
    }

    public function recursiveRand(): int {
        return Once::instance()->value<int>(new Onceable(
            __CLASS__.'@recursiveRand',
            $this,
            () ==> Once::instance()->value<int>(new Onceable(
                __CLASS__.'@recursiveRand:inner',
                $this,
                () ==> once_rand(),
            )),
        ));
    }
}

final class OnceCounter {
    public int $count = 0;
    public int $i = 0;

    public function increment(): int {
        return Once::instance()->value<int>(new Onceable(
            __CLASS__.'@increment',
            $this,
            () ==> {
                $this->count++;
                return $this->count;
            },
        ));
    }

    public function null(): ?int {
        return Once::instance()->value<?int>(new Onceable(
            __CLASS__.'@null',
            $this,
            (): ?int ==> {
                $this->i++;
                return null;
            },
        ));
    }
}

final class OnceUser {
    public function __construct(public string $name) {}
}

<<__EntryPoint>>
async function laravel_support_once_test(): Awaitable<void> {
    await (new OnceTest())->run();
}
