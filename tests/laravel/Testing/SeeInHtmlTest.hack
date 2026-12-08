namespace Hacklar\Test\Laravel\Testing;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Testing\Constraints\SeeInHtml;

/**
 * Port of laravel/framework tests/Testing/SeeInHtmlTest.php. Named
 * arguments are positional.
 */
final class SeeInHtmlTest extends TestCase {
    public function testCollapsesUnicodeWhitespaceFromHtmlEntities(): void {
        $constraint = new SeeInHtml('Hello World');
        self::assertTrue($constraint->matches(vec['<p>Hello&nbsp;World</p>']));
        self::assertTrue($constraint->matches(vec['<p>Hello&#8195;World</p>']));
        self::assertTrue(
            $constraint->matches(vec['<p>Hello&#12288;World</p>']),
        );
    }

    <<DataProvider('unicodeWhitespaceCharacters')>>
    public function testCollapsesRawUnicodeWhitespace(
        string $whitespace,
    ): void {
        $constraint = new SeeInHtml('Hello World');
        self::assertTrue(
            $constraint->matches(vec['<p>Hello'.$whitespace.'World</p>']),
        );
    }

    public function unicodeWhitespaceCharacters(): dict<string, vec<string>> {
        return dict[
            'no-break space (U+00A0)' => vec["\u{00A0}"],
            'en space (U+2002)' => vec["\u{2002}"],
            'em space (U+2003)' => vec["\u{2003}"],
            'thin space (U+2009)' => vec["\u{2009}"],
            'ideographic space (U+3000)' => vec["\u{3000}"],
        ];
    }

    public function testCollapsesMultipleAsciiWhitespace(): void {
        $constraint = new SeeInHtml('Hello World');
        self::assertTrue($constraint->matches(vec['<p>Hello   World</p>']));
        self::assertTrue($constraint->matches(vec["<p>Hello\tWorld</p>"]));
        self::assertTrue($constraint->matches(vec["<p>Hello\nWorld</p>"]));
        self::assertTrue($constraint->matches(vec["<p>Hello \t\n World</p>"]));
    }

    public function testFailsWhenValueIsAbsent(): void {
        $constraint = new SeeInHtml('Hello World');
        self::assertFalse($constraint->matches(vec['<p>Goodbye World</p>']));
    }

    public function testNegateInvertsTheAssertion(): void {
        $constraint = new SeeInHtml('Hello World', false, true);
        self::assertTrue($constraint->matches(vec['<p>Goodbye World</p>']));
        self::assertFalse($constraint->matches(vec['<p>Hello&nbsp;World</p>']));
    }

    public function testOrderedRespectsSequenceAcrossUnicodeWhitespace(): void {
        $constraint = new SeeInHtml('Hello&nbsp;beautiful&#8195;World', true);
        self::assertTrue(
            $constraint->matches(vec['Hello', 'beautiful', 'World']),
        );
        self::assertFalse($constraint->matches(vec['World', 'Hello']));
    }
}

<<__EntryPoint>>
async function laravel_testing_see_in_html_test(): Awaitable<void> {
    await (new SeeInHtmlTest())->run();
}
