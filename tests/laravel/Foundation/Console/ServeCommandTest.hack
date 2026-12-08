namespace Hacklar\Test\Laravel\Foundation\Console;

use type HackCompat\Testing\DataProvider;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\{CommandInput, OutputStyle};
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\ServeCommand;

/**
 * Port of laravel/framework tests/Foundation/Console/ServeCommandTest.php.
 *
 * Hack differences:
 * - The command is given its input with CommandInput::parse() over
 *   command-line tokens, where Laravel builds an ArrayInput against the
 *   definition; the anonymous subclass is the named TestingServeCommand,
 *   built with the application its constructor requires.
 * - The data provider's cases are positional rows; the names are comments.
 *
 * Added for this port: the option definition from the signature.
 */
final class ServeCommandTest extends TestCase {
    <<DataProvider('hostAndPortProvider')>>
    public function testHostAndPortParsing(
        string $host,
        string $expectedHost,
        ?string $expectedPort,
    ): void {
        $command = new TestingServeCommand(new Application('/app'));

        $command->setInput(CommandInput::parse(
            vec['--host='.$host],
            dict['host' => \Hacklar\OptionType::VALUE],
            OutputStyle::scripted(
                new MemoryHandle(),
                new MemoryHandle(),
                new MemoryHandle(),
                false,
            ),
        ));

        self::assertSame(
            tuple($expectedHost, $expectedPort),
            $command->getHostAndPortForTesting(),
        );
    }

    public function hostAndPortProvider(): vec<vec<?string>> {
        return vec[
            // hostname with port
            vec['localhost:8888', 'localhost', '8888'],
            // IPv4 address with port
            vec['127.0.0.1:8888', '127.0.0.1', '8888'],
            // IPv6 address with port
            vec['[::1]:8888', '[::1]', '8888'],
            // hostname without port
            vec['localhost', 'localhost', null],
            // IPv6 address without port
            vec['[::1]', '[::1]', null],
        ];
    }

    public function testOptionsComeFromTheSignature(): void {
        list($name, $arguments, $options) =
            (new ServeCommand(new Application('/app')))->getDefinition();

        self::assertSame('serve', $name);
        self::assertSame(vec[], $arguments);
        self::assertSame(
            vec['host', 'port', 'tries', 'no-reload'],
            \HH\Lib\Vec\map($options, $option ==> $option->getName()),
        );
        self::assertTrue($options[2]->acceptValue());
        self::assertFalse($options[3]->acceptValue());
    }
}

// Exposes ServeCommand's protected host and port parsing.
final class TestingServeCommand extends ServeCommand {
    public function getHostAndPortForTesting(): (string, ?string) {
        return $this->getHostAndPort();
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_serve_command_test(
): Awaitable<void> {
    await (new ServeCommandTest())->run();
}
