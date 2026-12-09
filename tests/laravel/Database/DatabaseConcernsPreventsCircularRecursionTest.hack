namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Concerns\PreventsCircularRecursion;

/**
 * Port of laravel/framework tests/Database/DatabaseConcernsPreventsCircularRecursionTest.php.
 *
 * withoutRecursion() takes the call's name, since Hack cannot hash the
 * calling frame as Laravel's Onceable does, and the default is always a
 * callback. A repeated call answers with its own default rather than the
 * first call's (the typed trait cannot keep the first call's callback for
 * a later call of another type parameter), so callStack(), whose default
 * reads the instance counter, returns the counter after the increment:
 * 1 and 2 where Laravel's eagerly passed default gives 0 and 1.
 *
 * Left out:
 * - testRecursiveDefaultCallbackIsCalledOnlyOncePerCallStack: Laravel
 *   stores the default's value for the rest of the call stack; the typed
 *   trait has no place to keep a value of the callback's type, so the
 *   default callback runs on each repeated call.
 */
final class DatabaseConcernsPreventsCircularRecursionTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        PreventsCircularRecursionWithRecursiveMethod::$globalStack = 0;
    }

    public function testRecursiveCallsArePreventedWithoutPreventingSubsequentCalls(
    ): void {
        $instance = new PreventsCircularRecursionWithRecursiveMethod();

        self::assertSame(
            0,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(0, $instance->instanceStack);

        self::assertSame(1, $instance->callStack());
        self::assertSame(
            1,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(1, $instance->instanceStack);

        self::assertSame(2, $instance->callStack());
        self::assertSame(
            2,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
    }

    public function testRecursiveDefaultCallbackIsCalledOnlyOnRecursion(
    ): void {
        $instance = new PreventsCircularRecursionWithRecursiveMethod();

        self::assertSame(0, $instance->defaultStack);
        self::assertSame(
            dict['instance' => 1, 'default' => 0],
            $instance->callCallableDefaultStack(),
        );
        self::assertSame(
            1,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(1, $instance->instanceStack);
        self::assertSame(1, $instance->defaultStack);

        self::assertSame(
            dict['instance' => 2, 'default' => 1],
            $instance->callCallableDefaultStack(),
        );
        self::assertSame(
            2,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(2, $instance->defaultStack);
    }

    public function testRecursiveCallsAreLimitedToIndividualInstances(): void {
        $instance = new PreventsCircularRecursionWithRecursiveMethod();
        $other = $instance->other();

        $instance->callStack();
        self::assertSame(
            1,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(1, $instance->instanceStack);
        self::assertSame(0, $other->instanceStack);

        $instance->callStack();
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(0, $other->instanceStack);

        $other->callStack();
        self::assertSame(
            3,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(1, $other->instanceStack);

        $other->callStack();
        self::assertSame(
            4,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(2, $other->instanceStack);
    }

    public function testRecursiveCallsToCircularReferenceCallsOtherInstanceOnce(
    ): void {
        $instance = new PreventsCircularRecursionWithRecursiveMethod();
        $other = $instance->other();

        $instance->callOtherStack();
        self::assertSame(
            2,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(1, $instance->instanceStack);
        self::assertSame(1, $other->instanceStack);

        $instance->callOtherStack();
        self::assertSame(
            4,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(2, $other->instanceStack);

        $other->callOtherStack();
        self::assertSame(
            6,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(3, $other->instanceStack);
        self::assertSame(3, $instance->instanceStack);

        $other->callOtherStack();
        self::assertSame(
            8,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(4, $other->instanceStack);
        self::assertSame(4, $instance->instanceStack);
    }

    public function testRecursiveCallsToCircularLinkedListCallsEachInstanceOnce(
    ): void {
        $instance = new PreventsCircularRecursionWithRecursiveMethod();
        $second = $instance->other();
        $third = new PreventsCircularRecursionWithRecursiveMethod($second);
        $instance->setOther($third);

        $instance->callOtherStack();
        self::assertSame(
            3,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(1, $instance->instanceStack);
        self::assertSame(1, $second->instanceStack);
        self::assertSame(1, $third->instanceStack);

        $second->callOtherStack();
        self::assertSame(
            6,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(2, $instance->instanceStack);
        self::assertSame(2, $second->instanceStack);
        self::assertSame(2, $third->instanceStack);

        $third->callOtherStack();
        self::assertSame(
            9,
            PreventsCircularRecursionWithRecursiveMethod::$globalStack,
        );
        self::assertSame(3, $instance->instanceStack);
        self::assertSame(3, $second->instanceStack);
        self::assertSame(3, $third->instanceStack);
    }
}

final class PreventsCircularRecursionWithRecursiveMethod {
    use PreventsCircularRecursion;

    public static int $globalStack = 0;
    public int $instanceStack = 0;
    public int $defaultStack = 0;
    private ?PreventsCircularRecursionWithRecursiveMethod $other = null;

    public function __construct(
        ?PreventsCircularRecursionWithRecursiveMethod $other = null,
    ) {
        $this->other =
            $other ?? new PreventsCircularRecursionWithRecursiveMethod($this);
    }

    public function other(): PreventsCircularRecursionWithRecursiveMethod {
        $other = $this->other;
        invariant($other is nonnull, 'The constructor links another instance');
        return $other;
    }

    public function setOther(
        PreventsCircularRecursionWithRecursiveMethod $other,
    ): void {
        $this->other = $other;
    }

    public function callStack(): int {
        return $this->withoutRecursion(
            'callStack',
            () ==> {
                static::$globalStack++;
                $this->instanceStack++;
                return $this->callStack();
            },
            () ==> $this->instanceStack,
        );
    }

    public function callCallableDefaultStack(): dict<string, int> {
        return $this->withoutRecursion(
            'callCallableDefaultStack',
            () ==> {
                static::$globalStack++;
                $this->instanceStack++;
                return $this->callCallableDefaultStack();
            },
            () ==> {
                $result = dict[
                    'instance' => $this->instanceStack,
                    'default' => $this->defaultStack,
                ];
                $this->defaultStack++;
                return $result;
            },
        );
    }

    public function callOtherStack(): int {
        return $this->withoutRecursion(
            'callOtherStack',
            () ==> {
                $this->other()->callStack();
                return $this->other()->callOtherStack();
            },
            () ==> $this->instanceStack,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_concerns_prevents_circular_recursion_test(
): Awaitable<void> {
    await (new DatabaseConcernsPreventsCircularRecursionTest())->run();
}
