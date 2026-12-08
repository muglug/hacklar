namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Parser;

/**
 * Port of laravel/framework tests/Console/ConsoleParserTest.php.
 *
 * Parser::parse returns a (name, arguments, options) tuple of
 * HackCompat\Console\InputArgument and InputOption, which stand in for
 * Symfony's input definitions. Array defaults are vec<string>.
 * Nothing is left out.
 */
final class ConsoleParserTest extends TestCase {
    public function testBasicParameterParsing(): void {
        $results = Parser::parse('command:name');
        self::assertSame('command:name', $results[0]);

        $results = Parser::parse('command:name {argument} {--option}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('argument', $results[1][0]->getName());
        self::assertSame('option', $results[2][0]->getName());
        self::assertFalse($results[2][0]->acceptValue());

        $results = Parser::parse('command:name {argument*} {--option=}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('argument', $results[1][0]->getName());
        self::assertTrue($results[1][0]->isArray());
        self::assertTrue($results[1][0]->isRequired());
        self::assertSame('option', $results[2][0]->getName());
        self::assertTrue($results[2][0]->acceptValue());

        $results = Parser::parse('command:name {argument?*} {--option=*}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('argument', $results[1][0]->getName());
        self::assertTrue($results[1][0]->isArray());
        self::assertFalse($results[1][0]->isRequired());
        self::assertSame('option', $results[2][0]->getName());
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());

        $results = Parser::parse(
            'command:name {argument?* : The argument description.}    {--option=* : The option description.}',
        );
        self::assertSame('command:name', $results[0]);
        self::assertSame('argument', $results[1][0]->getName());
        self::assertSame(
            'The argument description.',
            $results[1][0]->getDescription(),
        );
        self::assertTrue($results[1][0]->isArray());
        self::assertFalse($results[1][0]->isRequired());
        self::assertSame('option', $results[2][0]->getName());
        self::assertSame(
            'The option description.',
            $results[2][0]->getDescription(),
        );
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());

        $results = Parser::parse('command:name
            {argument?* : The argument description.}
            {--option=* : The option description.}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('argument', $results[1][0]->getName());
        self::assertSame(
            'The argument description.',
            $results[1][0]->getDescription(),
        );
        self::assertTrue($results[1][0]->isArray());
        self::assertFalse($results[1][0]->isRequired());
        self::assertSame('option', $results[2][0]->getName());
        self::assertSame(
            'The option description.',
            $results[2][0]->getDescription(),
        );
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());
    }

    public function testShortcutNameParsing(): void {
        $results = Parser::parse('command:name {--o|option}');
        self::assertSame('o', $results[2][0]->getShortcut());
        self::assertSame('option', $results[2][0]->getName());
        self::assertFalse($results[2][0]->acceptValue());

        $results = Parser::parse('command:name {--o|option=}');
        self::assertSame('o', $results[2][0]->getShortcut());
        self::assertSame('option', $results[2][0]->getName());
        self::assertTrue($results[2][0]->acceptValue());

        $results = Parser::parse('command:name {--o|option=*}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('o', $results[2][0]->getShortcut());
        self::assertSame('option', $results[2][0]->getName());
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());

        $results = Parser::parse(
            'command:name {--o|option=* : The option description.}',
        );
        self::assertSame('command:name', $results[0]);
        self::assertSame('o', $results[2][0]->getShortcut());
        self::assertSame('option', $results[2][0]->getName());
        self::assertSame(
            'The option description.',
            $results[2][0]->getDescription(),
        );
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());

        $results = Parser::parse('command:name
            {--o|option=* : The option description.}');
        self::assertSame('command:name', $results[0]);
        self::assertSame('o', $results[2][0]->getShortcut());
        self::assertSame('option', $results[2][0]->getName());
        self::assertSame(
            'The option description.',
            $results[2][0]->getDescription(),
        );
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());
    }

    public function testDefaultValueParsing(): void {
        $results = Parser::parse(
            'command:name {argument=defaultArgumentValue} {--option=defaultOptionValue}',
        );
        self::assertFalse($results[1][0]->isRequired());
        self::assertSame('defaultArgumentValue', $results[1][0]->getDefault());
        self::assertTrue($results[2][0]->acceptValue());
        self::assertSame('defaultOptionValue', $results[2][0]->getDefault());

        $results = Parser::parse(
            'command:name {argument=*defaultArgumentValue1,defaultArgumentValue2} {--option=*defaultOptionValue1,defaultOptionValue2}',
        );
        self::assertTrue($results[1][0]->isArray());
        self::assertFalse($results[1][0]->isRequired());
        self::assertEquals(
            vec['defaultArgumentValue1', 'defaultArgumentValue2'],
            $results[1][0]->getDefault(),
        );
        self::assertTrue($results[2][0]->acceptValue());
        self::assertTrue($results[2][0]->isArray());
        self::assertEquals(
            vec['defaultOptionValue1', 'defaultOptionValue2'],
            $results[2][0]->getDefault(),
        );
    }

    public function testArgumentDefaultValue(): void {
        $results = Parser::parse(
            'command:name {argument= : The argument description.}',
        );
        self::assertNull($results[1][0]->getDefault());

        $results = Parser::parse(
            'command:name {argument=default : The argument description.}',
        );
        self::assertSame('default', $results[1][0]->getDefault());
    }

    public function testOptionDefaultValue(): void {
        $results =
            Parser::parse('command:name {--option= : The option description.}');
        self::assertNull($results[2][0]->getDefault());

        $results = Parser::parse(
            'command:name {--option=default : The option description.}',
        );
        self::assertSame('default', $results[2][0]->getDefault());
    }

    public function testNameIsSpacesException(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Parser::parse(" \t\n\r\x0B\f"),
            'Unable to determine command name from signature.',
        );
    }

    public function testNameInEmptyException(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Parser::parse(''),
            'Unable to determine command name from signature.',
        );
    }
}

<<__EntryPoint>>
async function laravel_console_parser_test(): Awaitable<void> {
    await (new ConsoleParserTest())->run();
}
