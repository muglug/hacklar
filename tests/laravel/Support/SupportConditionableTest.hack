namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Support\Traits\Conditionable;

/**
 * Port of laravel/framework tests/Support/SupportConditionableTest.php.
 *
 * Left out: the callback-condition half of each test — Laravel accepts a
 * Closure as the condition and calls it, which needs a dynamic call on a
 * mixed value; Hack callers pass the evaluated value instead.
 * Left out: testWhenProxy and testUnlessProxy — the argumentless
 * higher-order proxy relies on __call and __get.
 */
final class SupportConditionableTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testWhenConditionCallback',
                async () ==> $this->testWhenConditionCallback(),
            ),
            tuple(
                'testWhenDefaultCallback',
                async () ==> $this->testWhenDefaultCallback(),
            ),
            tuple(
                'testUnlessConditionCallback',
                async () ==> $this->testUnlessConditionCallback(),
            ),
            tuple(
                'testUnlessDefaultCallback',
                async () ==> $this->testUnlessDefaultCallback(),
            ),
        ];
    }

    public function testWhenConditionCallback(): void {
        $logger = (new ConditionableLogger())
            ->when(
                2,
                ($logger, $condition) ==> $logger->log('when', $condition),
                ($logger, $condition) ==> $logger->log('default', $condition),
            );
        self::assertSame(vec['when', 2], $logger->values);

        $logger = (new ConditionableLogger())->log('init');
        $logger->when(
            $logger->has('init'),
            ($logger, $condition) ==> $logger->log('when', $condition),
            ($logger, $condition) ==> $logger->log('default', $condition),
        );
        self::assertSame(vec['init', 'when', true], $logger->values);
    }

    public function testWhenDefaultCallback(): void {
        $logger = (new ConditionableLogger())
            ->when(
                null,
                ($logger, $condition) ==> $logger->log('when', $condition),
                ($logger, $condition) ==> $logger->log('default', $condition),
            );
        self::assertSame(vec['default', null], $logger->values);

        $logger = new ConditionableLogger();
        $logger->when(
            $logger->has('missing'),
            ($logger, $condition) ==> $logger->log('when', $condition),
            ($logger, $condition) ==> $logger->log('default', $condition),
        );
        self::assertSame(vec['default', false], $logger->values);
    }

    public function testUnlessConditionCallback(): void {
        $logger = (new ConditionableLogger())
            ->unless(
                null,
                ($logger, $condition) ==> $logger->log('unless', $condition),
                ($logger, $condition) ==> $logger->log('default', $condition),
            );
        self::assertSame(vec['unless', null], $logger->values);

        $logger = new ConditionableLogger();
        $logger->unless(
            $logger->has('missing'),
            ($logger, $condition) ==> $logger->log('unless', $condition),
            ($logger, $condition) ==> $logger->log('default', $condition),
        );
        self::assertSame(vec['unless', false], $logger->values);
    }

    public function testUnlessDefaultCallback(): void {
        $logger = (new ConditionableLogger())
            ->unless(
                2,
                ($logger, $condition) ==> $logger->log('unless', $condition),
                ($logger, $condition) ==> $logger->log('default', $condition),
            );
        self::assertSame(vec['default', 2], $logger->values);

        $logger = (new ConditionableLogger())->log('init');
        $logger->unless(
            $logger->has('init'),
            ($logger, $condition) ==> $logger->log('unless', $condition),
            ($logger, $condition) ==> $logger->log('default', $condition),
        );
        self::assertSame(vec['init', 'default', true], $logger->values);
    }
}

final class ConditionableLogger {
    use Conditionable;

    public vec<mixed> $values = vec[];

    public function log(mixed ...$values): this {
        foreach ($values as $value)
            $this->values[] = $value;
        return $this;
    }

    public function has(mixed $value): bool {
        return C\contains($this->values, $value);
    }
}

<<__EntryPoint>>
async function laravel_support_conditionable_test(): Awaitable<void> {
    await (new SupportConditionableTest())->run();
}
