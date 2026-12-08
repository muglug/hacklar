namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Mail\Mailables\Headers;

/**
 * Port of laravel/framework tests/Mail/MailMailableHeadersTest.php.
 *
 * Nothing is left out.
 */
final class MailMailableHeadersTest extends TestCase {
    public function test(): void {
        $headers = new Headers(
            '434571BC.8070702@example.net',
            vec[
                '<19980506192030.26456.qmail@cr.yp.to>',
                '<19980507220459.5655.qmail@warren.demon.co.uk>',
                '<19980508103652.B21462@iconnect.co.ke>',
                '<19980509035615.40087@rucus.ru.ac.za>',
            ],
        );

        self::assertSame(
            '<19980506192030.26456.qmail@cr.yp.to> <19980507220459.5655.qmail@warren.demon.co.uk> <19980508103652.B21462@iconnect.co.ke> <19980509035615.40087@rucus.ru.ac.za>',
            $headers->referencesString(),
        );
    }
}

<<__EntryPoint>>
async function laravel_mail_mailable_headers_test(): Awaitable<void> {
    await (new MailMailableHeadersTest())->run();
}
