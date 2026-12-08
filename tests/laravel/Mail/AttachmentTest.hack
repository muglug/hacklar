namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Mail\Attachment;

/**
 * Port of laravel/framework tests/Mail/AttachmentTest.php.
 *
 * PHPUnit's expectExceptionObject becomes assertThrows with the class and
 * message. Nothing is left out.
 */
final class AttachmentTest extends TestCase {
    public function testFromUrlWithHttpScheme(): void {
        $attachment = Attachment::fromUrl('http://example.com/file.pdf');

        self::assertInstanceOf(Attachment::class, $attachment);
    }

    public function testFromUrlWithHttpsScheme(): void {
        $attachment = Attachment::fromUrl('https://example.com/file.pdf');

        self::assertInstanceOf(Attachment::class, $attachment);
    }

    public function testFromUrlThrowsForFtpScheme(): void {
        self::assertInvalidUrl('ftp://example.com/file.pdf');
    }

    public function testFromUrlThrowsForFileScheme(): void {
        self::assertInvalidUrl('file:///var/www/file.pdf');
    }

    public function testFromUrlThrowsForMailtoScheme(): void {
        self::assertInvalidUrl('mailto:user@example.com');
    }

    public function testFromUrlThrowsForInvalidUrl(): void {
        self::assertInvalidUrl('not-a-url');
    }

    public function testFromUrlThrowsForEmptyString(): void {
        self::assertInvalidUrl('');
    }

    public function testAsSetFilename(): void {
        $attachment = Attachment::fromPath('/path/to/file.pdf')
            ->as('renamed.pdf');

        self::assertSame('renamed.pdf', $attachment->as);
    }

    public function testWithMimeSetsMimeType(): void {
        $attachment = Attachment::fromPath('/path/to/file.pdf')
            ->withMime('application/pdf');

        self::assertSame('application/pdf', $attachment->mime);
    }

    public function testFluentChaining(): void {
        $attachment = Attachment::fromPath('/path/to/file.jpg')
            ->as('photo.jpg')
            ->withMime('image/jpeg');

        self::assertSame('photo.jpg', $attachment->as);
        self::assertSame('image/jpeg', $attachment->mime);
    }

    public function testIsEquivalentWithSamePath(): void {
        $a = Attachment::fromPath('/path/to/file.pdf')->as('file.pdf');
        $b = Attachment::fromPath('/path/to/file.pdf')->as('file.pdf');

        self::assertTrue($a->isEquivalent($b));
    }

    public function testIsEquivalentWithDifferentPaths(): void {
        $a = Attachment::fromPath('/path/to/a.pdf');
        $b = Attachment::fromPath('/path/to/b.pdf');

        self::assertFalse($a->isEquivalent($b));
    }

    public function testFromDataCreatesAttachment(): void {
        $attachment = Attachment::fromData(() ==> 'file content', 'report.txt');

        self::assertInstanceOf(Attachment::class, $attachment);
        self::assertSame('report.txt', $attachment->as);
    }

    private static function assertInvalidUrl(string $url): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Attachment::fromUrl($url),
            'Attachment URLs must use the http or https scheme.',
        );
    }
}

<<__EntryPoint>>
async function laravel_mail_attachment_test(): Awaitable<void> {
    await (new AttachmentTest())->run();
}
