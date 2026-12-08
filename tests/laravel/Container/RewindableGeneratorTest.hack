namespace Hacklar\Test\Laravel\Container;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\RewindableGenerator;

/**
 * Port of laravel/framework tests/Container/RewindableGeneratorTest.php.
 *
 * The count is always a function here (Hack has no int-or-callable
 * union), so testCountUsesProvidedValue passes one returning 999.
 */
final class RewindableGeneratorTest extends TestCase {
    public function testCountUsesProvidedValue(): void {
        $generator = new RewindableGenerator(
            () ==> {
                yield 'foo';
            },
            () ==> 999,
        );

        self::assertCount(999, $generator);
    }

    public function testCountUsesProvidedValueAsCallback(): void {
        $called = new Ref(0);

        $generator = new RewindableGenerator(
            () ==> {
                yield 'foo';
            },
            () ==> {
                $called->value++;
                return 500;
            },
        );

        // the count callback is called lazily
        self::assertSame(0, $called->value);

        self::assertCount(500, $generator);

        $generator->count();

        // the count callback is called only once
        self::assertSame(1, $called->value);
    }

    public function testIteratesEachTime(): void {
        $generator = new RewindableGenerator(
            () ==> {
                yield 'foo';
                yield 'bar';
            },
            () ==> 2,
        );

        self::assertSame(vec['foo', 'bar'], vec($generator));
        self::assertSame(vec['foo', 'bar'], vec($generator));
    }
}

<<__EntryPoint>>
async function laravel_container_rewindable_generator_test(): Awaitable<void> {
    await (new RewindableGeneratorTest())->run();
}
