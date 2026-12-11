namespace Hacklar\Test\Laravel\Integration\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Mail\{Attachment, Mailable};

/**
 * Port of laravel/framework tests/Integration/Mail/AttachingFromStorageTest.php.
 *
 * A storage attachment keeps its disk and path, and the mailable reads the
 * disk when the mail is built (the filesystem is asynchronous), so
 * checking for one needs no file on the disk.
 *
 * Left out:
 * - testItCanAttachFromStorage,
 *   testItCanAttachFromStorageAndFallbackToStorageNameAndMime,
 *   testItCanChainAttachWithMailMessage: a notification MailMessage takes
 *   path and data attachments only. Laravel reads the disk synchronously
 *   when the attachment is attached; the filesystem here is asynchronous,
 *   so storage attachments go on mailables, which read them when the mail
 *   is built (see NotificationMailMessageTest).
 */
final class AttachingFromStorageTest extends TestCase {
    public function testItCanCheckForStorageBasedAttachments(): void {
        $mailable = new Mailable();
        $mailable->attach(Attachment::fromStorage('/dir/foo.png'));

        self::assertTrue(
            $mailable->hasAttachment(Attachment::fromStorage('/dir/foo.png')),
        );
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromStorage('/dir/bar.png')),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_attaching_from_storage_test(
): Awaitable<void> {
    await (new AttachingFromStorageTest())->run();
}
