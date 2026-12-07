namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\HtmlString;

/**
 * Port of laravel/framework tests/Support/SupportHtmlStringTest.php.
 * Every test is ported. (string) casts are __toString(), and
 * assertIsString on the null HtmlString's string checks it is ''.
 */
final class SupportHtmlStringTest extends TestCase {
    public function testToHtml(): void {
        // Check if HtmlString correctly converts a basic HTML string
        $str = '<h1>foo</h1>';
        $html = new HtmlString('<h1>foo</h1>');
        self::assertEquals($str, $html->toHtml());

        // Check if HtmlString correctly preserves leading blank spaces in the HTML string
        $startWithBlankSpaces = '   <h1>      foo</h1>';
        $html = new HtmlString('   <h1>      foo</h1>');
        self::assertEquals($startWithBlankSpaces, $html->toHtml());

        // Check if HtmlString correctly preserves trailing blank spaces in the HTML string
        $endsWithBlankSpaces = '<h1>foo       </h1>   ';
        $html = new HtmlString('<h1>foo       </h1>   ');
        self::assertEquals($endsWithBlankSpaces, $html->toHtml());

        // Check if HtmlString correctly handles an empty string
        $emptyHtml = new HtmlString('');
        self::assertSame('', $emptyHtml->toHtml());

        // Check if HtmlString correctly converts a plain text string
        $str = 'foo bar';
        $html = new HtmlString($str);
        self::assertEquals($str, $html->toHtml());
    }

    public function testToString(): void {
        $str = '<h1>foo</h1>';
        $html = new HtmlString('<h1>foo</h1>');
        self::assertEquals($str, $html->__toString());

        // Check if HtmlString gracefully handles a null value
        $html = new HtmlString(null);
        self::assertSame('', $html->__toString());
    }

    public function testIsEmpty(): void {
        // Check if HtmlString correctly identifies an empty string as empty
        self::assertTrue((new HtmlString(''))->isEmpty());

        // Check if HtmlString identifies a null value as empty
        self::assertTrue((new HtmlString(null))->isEmpty());

        // HtmlString with whitespace should not be considered as empty
        self::assertFalse((new HtmlString('   '))->isEmpty());

        // HtmlString with content should not be considered as empty
        self::assertFalse((new HtmlString('<p>Hello</p>'))->isEmpty());
    }

    public function testIsNotEmpty(): void {
        self::assertTrue((new HtmlString('foo'))->isNotEmpty());
    }
}

<<__EntryPoint>>
async function laravel_support_html_string_test(): Awaitable<void> {
    await (new SupportHtmlStringTest())->run();
}
