namespace Hacklar\Test\Laravel\Mail;

use type Illuminate\Mail\Mailable;

/**
 * Port of laravel/framework tests/Mail/MailMailableAssertionsTest.php.
 *
 * Every case is ported. Hack differences: the assert* helpers are async,
 * so the stubs override the async renderForAssertions(); and they fail
 * with an InvariantException rather than PHPUnit's AssertionFailedError.
 */
final class MailMailableAssertionsTest extends \Hacklar\Test\Laravel\TestCase {
    public async function testMailableAssertSeeInTextPassesWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInText('First Item');
    }

    public async function testMailableAssertSeeInTextFailsWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInText('Fourth Item'),
        );
    }

    public async function testMailableAssertDontSeeInTextPassesWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertDontSeeInText('Fourth Item');
    }

    public async function testMailableAssertDontSeeInTextFailsWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertDontSeeInText('First Item'),
        );
    }

    public async function testMailableAssertSeeInHtmlPassesWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInHtml('Fourth & Fifth Item');

        await $mailable->assertSeeInHtml('<li>First Item</li>', false);
    }

    public async function testMailableAssertSeeInHtmlFailsWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInHtml('<li>Fourth Item</li>'),
        );
    }

    public async function testMailableAssertDontSeeInHtmlPassesWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertDontSeeInHtml('<li>Fourth Item</li>');
    }

    public async function testMailableAssertDontSeeInHtmlEscapedFailsWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertDontSeeInHtml('Fourth & Fifth Item'),
        );
    }

    public async function testMailableAssertDontSeeInHtmlUnescapedFailsWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertDontSeeInHtml('<li>First Item</li>', false),
        );
    }

    public async function testMailableAssertSeeInOrderTextPassesWhenPresentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInOrderInText(vec[
            'First Item',
            'Second Item',
            'Third Item',
        ]);
    }

    public async function testMailableAssertSeeInOrderTextFailsWhenAbsentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInOrderInText(vec[
                'First Item',
                'Third Item',
                'Second Item',
            ]),
        );
    }

    public async function testMailableAssertInOrderHtmlPassesWhenPresentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInOrderInHtml(vec[
            'Third Item',
            'Fourth & Fifth Item',
            'Sixth Item',
        ]);

        await $mailable->assertSeeInOrderInHtml(
            vec[
                '<li>First Item</li>',
                '<li>Second Item</li>',
                '<li>Third Item</li>',
            ],
            false,
        );
    }

    public async function testMailableAssertInOrderHtmlFailsWhenAbsentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInOrderInHtml(vec[
                '<li>Second Item</li>',
                '<li>First Item</li>',
                '<li>Third Item</li>',
            ]),
        );
    }

    public async function testMailableAssertSeeInTextWithApostrophePassesWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInText("It's a wonderful day");
    }

    public async function testMailableAssertSeeInTextWithApostropheFailsWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInText("It's not a wonderful day"),
        );
    }

    public async function testMailableAssertDontSeeInTextWithApostrophePassesWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertDontSeeInText("It's not a wonderful day");
    }

    public async function testMailableAssertDontSeeInTextWithApostropheFailsWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertDontSeeInText("It's a wonderful day"),
        );
    }

    public async function testMailableAssertSeeInHtmlWithApostropheFailsWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==>
                $mailable->assertSeeInHtml("<li>It's not a wonderful day</li>"),
        );
    }

    public async function testMailableAssertDontSeeInHtmlWithApostrophePassesWhenAbsent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertDontSeeInHtml(
            "<li>It's not a wonderful day</li>",
        );
    }

    public async function testMailableAssertDontSeeInHtmlWithApostropheFailsWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertDontSeeInHtml(
                "<li>It's a wonderful day</li>",
                false,
            ),
        );
    }

    public async function testMailableAssertSeeInHtmlWithBladeEscapedApostrophePassesWhenPresent(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestBladeEscapedStub();

        await $mailable->assertSeeInHtml("It's a wonderful day");
    }

    public async function testMailableAssertSeeInOrderInHtmlWithApostrophePassesWhenPresentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await $mailable->assertSeeInOrderInHtml(vec[
            'First Item',
            'Sixth Item',
            'It\'s a wonderful day',
        ]);

        await $mailable->assertSeeInOrderInHtml(
            vec[
                '<li>First Item</li>',
                '<li>It\'s a wonderful day</li>',
            ],
            false,
        );
    }

    public async function testMailableAssertSeeInOrderInHtmlWithApostropheFailsWhenAbsentInOrder(
    ): Awaitable<void> {
        $mailable = new MailMailableAssertionsTestStub();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertSeeInOrderInHtml(vec[
                'It\'s a wonderful day',
                'First Item',
                'Sixth Item',
            ]),
        );
    }
}

final class MailMailableAssertionsTestStub extends Mailable {
    <<__Override>>
    protected async function renderForAssertions(
    ): Awaitable<(string, string)> {
        $text = <<<'EOD'
# List
- First Item
- Second Item
- Third Item
- Fourth & Fifth Item
- Sixth Item
- It's a wonderful day
EOD;

        $html = <<<'EOD'
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
</style>
</head>
<body>
<h1>List</h1>
<ul>
<li>First Item</li>
<li>Second Item</li>
<li>Third Item</li>
<li>Fourth &amp; Fifth Item</li>
<li>Sixth Item</li>
<li>It's a wonderful day</li>
</ul>
</body>
</html>
EOD;

        return tuple($html, $text);
    }
}

final class MailMailableAssertionsTestBladeEscapedStub extends Mailable {
    <<__Override>>
    protected async function renderForAssertions(
    ): Awaitable<(string, string)> {
        $text = "It's a wonderful day";

        $html = <<<'EOD'
<!DOCTYPE html>
<html>
<body>
<div>It&#039;s a wonderful day</div>
</body>
</html>
EOD;

        return tuple($html, $text);
    }
}

<<__EntryPoint>>
async function laravel_mail_mailable_assertions_test(): Awaitable<void> {
    await (new MailMailableAssertionsTest())->run();
}
