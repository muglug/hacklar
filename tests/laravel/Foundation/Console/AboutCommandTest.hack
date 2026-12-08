namespace Hacklar\Test\Laravel\Foundation\Console;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HackCompat\Foundation\AboutFormat;
use type Illuminate\Foundation\Console\AboutCommand;

/**
 * Port of laravel/framework tests/Foundation/Console/AboutCommandTest.php.
 *
 * format() returns an AboutFormat wrapping the closure, since a closure
 * detail value cannot be told apart from others in Hack; the tests call
 * its resolve closure where Laravel calls value($format, $isJson).
 * Providers are instance methods, as Hack bans dynamic static calls.
 */
final class AboutCommandTest extends TestCase {
    <<DataProvider('cliDataProvider')>>
    public function testItCanFormatForCliInterface(
        AboutFormat $format,
        mixed $expected,
    ): void {
        self::assertSame($expected, ($format->resolve)(false));
    }

    public function cliDataProvider(): vec<vec<mixed>> {
        $console = (mixed $value) ==> $value === true ? 'YES' : 'NO';
        return vec[
            vec[AboutCommand::format(true, $console), 'YES'],
            vec[AboutCommand::format(false, $console), 'NO'],
        ];
    }

    <<DataProvider('jsonDataProvider')>>
    public function testItCanFormatForJsonInterface(
        AboutFormat $format,
        mixed $expected,
    ): void {
        self::assertSame($expected, ($format->resolve)(true));
    }

    public function jsonDataProvider(): vec<vec<mixed>> {
        $json = (mixed $value) ==> $value === true ? 'YES' : 'NO';
        return vec[
            vec[AboutCommand::format(true, null, $json), 'YES'],
            vec[AboutCommand::format(false, null, $json), 'NO'],
        ];
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_about_command_test(
): Awaitable<void> {
    await (new AboutCommandTest())->run();
}
