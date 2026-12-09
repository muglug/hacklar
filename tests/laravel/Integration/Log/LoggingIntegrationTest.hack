namespace Hacklar\Test\Laravel\Integration\Log;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Log\Events\MessageLogged;
use type Illuminate\Log\Logger;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Integration/Log/LoggingIntegrationTest.php.
 *
 * The logger writes to a sink instead of the default stack, and
 * Event::fake([MessageLogged::class]) is an EventFake set as the logger's
 * event dispatcher.
 */
final class LoggingIntegrationTest extends TestCase {
    public function testLoggingCanBeRunWithoutEncounteringExceptions(): void {
        $logger = new Logger(\Hacklar\LogLevel::DEBUG, $_ ==> {});

        $logger->info('Hello World');

        self::assertTrue(true);
    }

    public function testCallingLoggerDirectlyDispatchesOneEvent(): void {
        $events = new EventFake<MessageLogged>();
        $logger = new Logger(\Hacklar\LogLevel::DEBUG, $_ ==> {});
        $logger->setEventDispatcher($events);

        $logger->debug('my debug message');

        $events->assertDispatchedTimes<MessageLogged>(1);
    }
}

<<__EntryPoint>>
async function laravel_integration_log_logging_integration_test(
): Awaitable<void> {
    await (new LoggingIntegrationTest())->run();
}
