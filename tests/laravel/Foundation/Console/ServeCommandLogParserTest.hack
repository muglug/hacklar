namespace Hacklar\Test\Laravel\Foundation\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Console\ServeCommand;

/**
 * Port of laravel/framework
 * tests/Foundation/Console/ServeCommandLogParserTest.php.
 *
 * expectExceptionObject() is assertThrows() with the exception's class
 * and message.
 */
final class ServeCommandLogParserTest extends TestCase {
    public function testExtractRequestPortWithValidLogLine(): void {
        $line = '[Mon Nov 19 10:30:45 2024] :8080 Info';

        self::assertEquals(8080, ServeCommand::getRequestPortFromLine($line));
    }

    public function testExtractRequestPortWithValidLogLineAndExtraData(): void {
        $line = '[Mon Nov 19 10:30:45 2024] :3000 [Client Connected]';

        self::assertEquals(3000, ServeCommand::getRequestPortFromLine($line));
    }

    public function testExtractRequestPortWithValidLogLineWithoutDate(): void {
        $line = ':5000 [Server Started]';

        self::assertEquals(5000, ServeCommand::getRequestPortFromLine($line));
    }

    public function testExtractRequestPortWithMissingPort(): void {
        self::assertInvalidLine('[Mon Nov 19 10:30:45 2024] Info');
    }

    public function testExtractRequestPortWithInvalidPortFormat(): void {
        self::assertInvalidLine('[Mon Nov 19 10:30:45 2024] :abcd Info');
    }

    public function testExtractRequestPortWithEmptyLogLine(): void {
        self::assertInvalidLine('');
    }

    public function testExtractRequestPortWithWhitespaceOnlyLine(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> ServeCommand::getRequestPortFromLine('   '),
            'Failed to extract the request port. Ensure the log line contains a valid port:    ',
        );
    }

    public function testExtractRequestPortWithRandomString(): void {
        self::assertInvalidLine('Random log entry without port');
    }

    private static function assertInvalidLine(string $line): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> ServeCommand::getRequestPortFromLine($line),
            'Failed to extract the request port. Ensure the log line contains a valid port: '.
            $line,
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_serve_command_log_parser_test(
): Awaitable<void> {
    await (new ServeCommandLogParserTest())->run();
}
