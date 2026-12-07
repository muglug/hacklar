namespace Hacklar\Test\Laravel\Console;

use namespace HH\Lib\IO;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\OutputStyle;

/**
 * Port of laravel/framework tests/Console/OutputStyleTest.php.
 *
 * Styles write to in-memory handles in place of ArrayInput and
 * BufferedOutput, and verbosities are this port's integers (0 normal,
 * 1 verbose) in place of Symfony's constants.
 * Left out: testDetectsNewLineOnUnderlyingOutput — an OutputStyle writes
 * to a handle, not to another OutputStyle.
 */
final class OutputStyleTest extends TestCase {
    public async function testDetectsNewLine(): Awaitable<void> {
        $style = self::style();

        self::assertFalse($style->newLineWritten());

        await $style->newLine();
        self::assertTrue($style->newLineWritten());
    }

    public async function testDetectsNewLineOnWrite(): Awaitable<void> {
        $style = self::style();

        await $style->write('Foo');
        self::assertFalse($style->newLineWritten());

        await $style->write('Foo', true);
        self::assertTrue($style->newLineWritten());
    }

    public async function testDetectsNewLineOnWriteln(): Awaitable<void> {
        $style = self::style();

        await $style->writeln('Foo');
        self::assertTrue($style->newLineWritten());
    }

    public async function testDetectsNewLineOnlyOnOutput(): Awaitable<void> {
        $style = self::style();

        $style->verbosity = 0;

        await $style->writeln('Foo', 1);
        self::assertFalse($style->newLineWritten());

        $style->verbosity = 1;

        await $style->writeln('Foo', 1);
        self::assertTrue($style->newLineWritten());
    }

    private static function style(): OutputStyle {
        return OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        );
    }
}

<<__EntryPoint>>
async function laravel_console_output_style_test(): Awaitable<void> {
    await (new OutputStyleTest())->run();
}
