namespace Hacklar\Test\Laravel\Log;

use type Hacklar\LogLevel;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Log\Events\MessageLogged;
use type Illuminate\Log\Logger;
use namespace HH\Lib\Vec;

/**
 * Port of laravel/framework tests/Log/LogLoggerTest.php.
 *
 * The logger writes JSON lines to a sink rather than to a Monolog handler,
 * so the records here are those lines decoded. The dispatcher is typed to
 * MessageLogged and set with setEventDispatcher(). Without a dispatcher,
 * listen() keeps the callback on the logger rather than throwing, so
 * testListenShortcutFailsWithNoDispatcher becomes
 * testListenShortcutWithNoDispatcher. The anonymous Arrayable classes are
 * named ones.
 */
final class LogLoggerTest extends TestCase {
    public function testMethodsPassErrorAdditionsToMonolog(): void {
        list($writer, $records) = self::logger();

        $writer->error('foo');

        self::assertSame('error', $records()[0]['level']);
        self::assertSame('foo', $records()[0]['message']);
        self::assertSame(dict[], $records()[0]['context']);
    }

    public function testContextIsAddedToAllSubsequentLogs(): void {
        list($writer, $records) = self::logger();

        $writer->withContext(dict['bar' => 'baz']);
        $writer->error('foo');

        self::assertSame(dict['bar' => 'baz'], $records()[0]['context']);
    }

    public function testContextIsFlushed(): void {
        list($writer, $records) = self::logger();

        $writer->withContext(dict['bar' => 'baz']);
        $writer->withoutContext();
        $writer->error('foo');

        self::assertSame(dict[], $records()[0]['context']);
    }

    public function testContextKeysCanBeRemovedForSubsequentLogs(): void {
        list($writer, $records) = self::logger();

        $writer->withContext(dict['bar' => 'baz', 'forget' => 'me']);
        $writer->withoutContext(vec['forget']);
        $writer->error('foo');

        self::assertSame(dict['bar' => 'baz'], $records()[0]['context']);
    }

    public function testLoggerFiresEventsDispatcher(): void {
        list($writer, $_) = self::logger();
        $events = new Dispatcher<MessageLogged>();
        $writer->setEventDispatcher($events);
        $logged = new \HH\Lib\Ref(vec[]);
        $events->listen(async (MessageLogged $event) ==> {
            $logged->value[] = $event;
        });

        $writer->error('foo');

        self::assertSame(1, \HH\Lib\C\count($logged->value));
        self::assertSame(LogLevel::ERROR, $logged->value[0]->level);
        self::assertSame('foo', $logged->value[0]->message);
        self::assertSame(dict[], $logged->value[0]->context);
    }

    // Without a dispatcher, listen() keeps the callback on the logger.
    public function testListenShortcutWithNoDispatcher(): void {
        list($writer, $_) = self::logger();
        $logged = new \HH\Lib\Ref(vec[]);
        $writer->listen((MessageLogged $event) ==> {
            $logged->value[] = $event;
        });

        $writer->error('foo');

        self::assertSame(1, \HH\Lib\C\count($logged->value));
        self::assertSame('foo', $logged->value[0]->message);
    }

    public async function testListenShortcut(): Awaitable<void> {
        list($writer, $_) = self::logger();
        $events = new Dispatcher<MessageLogged>();
        $writer->setEventDispatcher($events);
        $called = new \HH\Lib\Ref(false);
        $writer->listen((MessageLogged $_) ==> {
            $called->value = true;
        });

        self::assertTrue($events->hasListeners());

        await $events->dispatch(
            new MessageLogged(LogLevel::INFO, 'foo', dict[]),
        );

        self::assertTrue($called->value);
        self::assertSame($events, $writer->getEventDispatcher());
    }

    public function testComplexContextManipulation(): void {
        list($writer, $records) = self::logger();

        $writer->withContext(dict['user_id' => 123, 'action' => 'login']);
        $writer->withContext(
            dict['ip' => '127.0.0.1', 'timestamp' => '1986-10-29'],
        );
        $writer->withoutContext(vec['timestamp']);
        $writer->info('User action');

        self::assertSame(
            dict['user_id' => 123, 'action' => 'login', 'ip' => '127.0.0.1'],
            $records()[0]['context'],
        );
    }

    public function testSkipsSerializationWhenLogLevelNotHandled(): void {
        list($writer, $_) = self::logger(LogLevel::ERROR);
        $arrayable = new LogLoggerTestArrayable();

        $writer->debug($arrayable);

        self::assertFalse($arrayable->wasCalled);
    }

    public function testSerializesWhenLogLevelIsHandled(): void {
        list($writer, $records) = self::logger(LogLevel::DEBUG);
        $arrayable = new LogLoggerTestArrayable();

        $writer->debug($arrayable);

        self::assertTrue($arrayable->wasCalled);
        self::assertSame('debug', $records()[0]['level']);
    }

    private static function logger(
        LogLevel $minimum = LogLevel::DEBUG,
    ): (Logger, (function(): vec<LogLoggerTestRecord>)) {
        $lines = new \HH\Lib\Ref(vec[]);
        $writer = new Logger($minimum, (string $line) ==> {
            $lines->value[] = $line;
        });
        return tuple(
            $writer,
            () ==> Vec\map(
                $lines->value,
                $line ==> \json_decode($line, true) as LogLoggerTestRecord,
            ),
        );
    }
}

type LogLoggerTestRecord = shape(
    'level' => string,
    'message' => string,
    'context' => mixed,
    ...
);

final class LogLoggerTestArrayable implements Arrayable<string, string> {
    public bool $wasCalled = false;

    public function toArray(): dict<string, string> {
        $this->wasCalled = true;
        return dict['serialized' => 'data'];
    }
}

<<__EntryPoint>>
async function laravel_log_logger_test(): Awaitable<void> {
    await (new LogLoggerTest())->run();
}
