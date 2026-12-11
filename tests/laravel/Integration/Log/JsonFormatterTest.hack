namespace Hacklar\Test\Laravel\Integration\Log;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Log\Logger;

final class ContextProvidingException extends \Exception {}

final class AnotherContextProvidingException extends \Exception {}

final class ObjectContextException extends \Exception {}

/**
 * Port of laravel/framework tests/Integration/Log/JsonFormatterTest.php.
 *
 * Hack-forced differences:
 * - There is no Monolog TestHandler or testbench application: the logger
 *   writes JSON lines to a closure, the handler is bound on a fresh
 *   container, and its report() takes the request.
 * - Laravel's ContextProvidingException, AnotherContextProvidingException
 *   and ObjectContextException return their context from a context()
 *   method found by name; Hack cannot call a method found by name, so the
 *   handler's buildContextUsing() callback supplies it for each class.
 * - testNonScalarContextValuesAreNormalized: the stdClass in the context
 *   is written as a JSON object, read back as a dict.
 *
 * Left out:
 * - testStackDriverEnrichesBothHandlersOnDirectLogging,
 *   testStackDriverSkipsEnrichmentOnBothHandlersWhenReporting: a Monolog
 *   logger with two handlers, which the single-closure logger has no
 *   counterpart for.
 * - testFormatterHandlesNormalizationDepthLimit: Monolog's
 *   setMaxNormalizeDepth() is not ported; the depth limit is Monolog's
 *   default of 9.
 * - testNoHandlerSet_mergesExceptionContext: without a handler the
 *   context comes only from the exception's context() method found by
 *   name, which Hack has no counterpart for.
 */
final class JsonFormatterTest extends TestCase {
    private vec<dict<arraykey, mixed>> $logs = vec[];
    private ?Container $previous = null;

    <<__Override>>
    protected function setUp(): void {
        $this->logs = vec[];
        $this->previous = Container::getInstance();
        $container = new Container();
        Container::setInstance($container);
        $handler = (new Handler(false, $this->logger()))->buildContextUsing(
            $e ==> {
                if ($e is ContextProvidingException)
                    return dict['foo' => 'bar'];
                if ($e is AnotherContextProvidingException)
                    return dict['outer_key' => 'outer_value'];
                if ($e is ObjectContextException)
                    return dict['nested' => new \stdClass()];
                return dict[];
            },
        );
        $container->instance<Handler>($handler);
    }

    <<__Override>>
    protected function tearDown(): void {
        $previous = $this->previous;
        if ($previous is nonnull) Container::setInstance($previous);
    }

    private function logger(): Logger {
        return new Logger(\Hacklar\LogLevel::DEBUG, $line ==> {
            $this->logs[] = dict<arraykey, mixed>(
                \json_decode($line, true, 512, \JSON_FB_HACK_ARRAYS)
                    as dict<_, _>,
            );
        });
    }

    private function handler(): Handler {
        return Container::getInstance()->make<Handler>();
    }

    private function exceptionData(): dict<arraykey, mixed> {
        $context = (\HH\Lib\C\lastx($this->logs)['context'] ?? null)
            as dict<_, _>;
        return ($context['exception'] ?? null) as dict<_, _>;
    }

    public function testExceptionContextIsEnrichedOnDirectLogging(): void {
        $this->logger()->error(
            'fail',
            dict[
                'exception' =>
                    new ContextProvidingException('Something went wrong'),
            ],
        );
        $data = $this->exceptionData();
        self::assertSame('bar', $data['foo'] ?? null);
        self::assertSame(
            ContextProvidingException::class,
            $data['class'] ?? null,
        );
    }

    public function testExceptionContextIsNotDuplicatedWhenGoingThroughReport(
    ): void {
        $this->handler()->report(
            new \Illuminate\Http\Request('GET', '/'),
            new ContextProvidingException('Something went wrong'),
        );
        $context = (\HH\Lib\C\lastx($this->logs)['context'] ?? null)
            as dict<_, _>;
        self::assertSame('bar', $context['foo'] ?? null);
    }

    public function testPreviousExceptionContextIsAlsoEnriched(): void {
        $previous = new ContextProvidingException('Root cause');
        $outer = new \RuntimeException('Wrapper', 0, $previous);
        $this->logger()->error('fail', dict['exception' => $outer]);
        $data = $this->exceptionData();
        self::assertSame(\RuntimeException::class, $data['class'] ?? null);
        $previousData = ($data['previous'] ?? null) as dict<_, _>;
        self::assertSame(
            ContextProvidingException::class,
            $previousData['class'] ?? null,
        );
        self::assertSame('bar', $previousData['foo'] ?? null);
    }

    public function testExceptionWithoutContextMethodIsNotEnriched(): void {
        $this->logger()->error(
            'fail',
            dict['exception' => new \RuntimeException('Plain exception')],
        );
        $data = $this->exceptionData();
        self::assertSame(\RuntimeException::class, $data['class'] ?? null);
        self::assertSame('Plain exception', $data['message'] ?? null);
        self::assertFalse(\HH\Lib\C\contains_key($data, 'foo'));
    }

    public function testReportEnrichesPreviousExceptionContext(): void {
        $exception = new \RuntimeException(
            'Wrapper',
            0,
            new ContextProvidingException('Root cause'),
        );

        $this->handler()
            ->report(new \Illuminate\Http\Request('GET', '/'), $exception);

        $context = (\HH\Lib\C\lastx($this->logs)['context'] ?? null)
            as dict<_, _>;
        self::assertFalse(\HH\Lib\C\contains_key($context, 'foo'));
        $data = $this->exceptionData();
        self::assertFalse(\HH\Lib\C\contains_key($data, 'foo'));
        $previousData = ($data['previous'] ?? null) as dict<_, _>;
        self::assertSame(
            ContextProvidingException::class,
            $previousData['class'] ?? null,
        );
        self::assertSame('bar', $previousData['foo'] ?? null);
    }

    public function testContextCallbacksAreIncludedInFormatterEnrichment(
    ): void {
        $this->handler()->buildContextUsing(
            $_e ==> dict['callback_key' => 'callback_value'],
        );

        $this->logger()->error(
            'fail',
            dict[
                'exception' => new ContextProvidingException('With callbacks'),
            ],
        );

        $data = $this->exceptionData();
        self::assertSame('bar', $data['foo'] ?? null);
        self::assertSame('callback_value', $data['callback_key'] ?? null);
    }

    public function testNonScalarContextValuesAreNormalized(): void {
        $this->logger()->error(
            'fail',
            dict[
                'exception' =>
                    new ObjectContextException('Has objects in context'),
            ],
        );

        $data = $this->exceptionData();
        self::assertTrue(($data['nested'] ?? null) is dict<_, _>);
        self::assertSame(ObjectContextException::class, $data['class'] ?? null);
    }

    public function testBothOuterAndPreviousContextEnrichedOnDirectLogging(
    ): void {
        $previous = new ContextProvidingException('Root cause');
        $outer = new AnotherContextProvidingException('Wrapper', 0, $previous);

        $this->logger()->error('fail', dict['exception' => $outer]);

        $data = $this->exceptionData();
        self::assertSame('outer_value', $data['outer_key'] ?? null);
        self::assertSame(
            AnotherContextProvidingException::class,
            $data['class'] ?? null,
        );
        $previousData = ($data['previous'] ?? null) as dict<_, _>;
        self::assertSame('bar', $previousData['foo'] ?? null);
        self::assertSame(
            ContextProvidingException::class,
            $previousData['class'] ?? null,
        );
        self::assertFalse(\HH\Lib\C\contains_key($data, 'foo'));
        self::assertFalse(\HH\Lib\C\contains_key($previousData, 'outer_key'));
    }

    public function testBothOuterAndPreviousContextOnReport(): void {
        $previous = new ContextProvidingException('Root cause');
        $outer = new AnotherContextProvidingException('Wrapper', 0, $previous);

        $this->handler()
            ->report(new \Illuminate\Http\Request('GET', '/'), $outer);

        $context = (\HH\Lib\C\lastx($this->logs)['context'] ?? null)
            as dict<_, _>;
        self::assertSame('outer_value', $context['outer_key'] ?? null);
        $data = $this->exceptionData();
        self::assertFalse(\HH\Lib\C\contains_key($data, 'outer_key'));
        $previousData = ($data['previous'] ?? null) as dict<_, _>;
        self::assertSame('bar', $previousData['foo'] ?? null);
        self::assertSame(
            ContextProvidingException::class,
            $previousData['class'] ?? null,
        );
    }

    public function testFormatWritesTheRecordFields(): void {
        $line = (new \Illuminate\Log\Formatters\JsonFormatter())->format(shape(
            'time' => '2026-01-01T00:00:00+00:00',
            'level' => 'info',
            'message' => 'hello',
            'context' => dict['user' => 1],
            'extra' => dict['request' => 'abc'],
        ));
        self::assertSame(
            '{"time":"2026-01-01T00:00:00+00:00","level":"info","message":"hello","context":{"user":1},"extra":{"request":"abc"}}',
            $line,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_log_json_formatter_test(): Awaitable<void> {
    await (new JsonFormatterTest())->run();
}
