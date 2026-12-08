namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Mail\Attachable;
use type Illuminate\Http\Testing\File;
use type Illuminate\Mail\{Attachment, Mailable};

/**
 * Port of laravel/framework tests/Mail/AttachableTest.php.
 *
 * Attachment macros are not ported (no runtime magic), so:
 * - testItCanHaveMacroConstructors builds the attachment with a static
 *   helper, AttachableTestInvoiceAttachable::fromInvoice(), in place of
 *   the fromInvoice macro; the rest of the case is unchanged.
 * - testItCanUtiliseExistingApisOnNonMailBasedResourcesWithPath and
 *   ...WithArgs drop the macro'd size() argument (99) from the recorded
 *   arguments.
 * The anonymous attachables, mailables and notification become the named
 * AttachableTest* classes below; the notification records its arguments
 * in a vec, since Hack has no func_get_args(). Mailable::build() is async
 * and protected, so the mailables override it as public. Nothing is left
 * out.
 */
final class AttachableTest extends TestCase {
    public function testItCanHaveMacroConstructors(): void {
        $mailable = new Mailable();

        $mailable->attach(new AttachableTestInvoiceAttachable());

        self::assertSame(
            shape(
                'data' => 'pdf content',
                'name' => 'bar',
                'options' => shape('mime' => 'image/jpeg'),
            ),
            $mailable->rawAttachments[0],
        );
    }

    public function testItCanUtiliseExistingApisOnNonMailBasedResourcesWithPath(
    ): void {
        $notification = new AttachableTestNotification();
        $attachable = new AttachableTestPathAttachable();

        $attachable->toMailAttachment()->attachWith(
            ($path, $attachment) ==> $notification->withPathAttachment(
                vec[$path, $attachment->as, $attachment->mime],
            ),
            ($_, $_) ==> null,
        );

        self::assertSame(
            vec['foo.jpg', 'bar', 'text/css'],
            $notification->pathArgs,
        );
    }

    public function testItCanUtiliseExistingApisOnNonMailBasedResourcesWithArgs(
    ): void {
        $notification = new AttachableTestNotification();
        $attachable = new AttachableTestDataAttachable();

        $attachable->toMailAttachment()->attachWith(
            ($_, $_) ==> null,
            ($data, $attachment) ==> $notification->withDataAttachment(
                vec[$data(), $attachment->as, $attachment->mime],
            ),
        );

        self::assertSame(
            vec['expected attachment body', 'bar', 'text/css'],
            $notification->dataArgs,
        );
    }

    public async function testFromUrlMethod(): Awaitable<void> {
        $mailable = new AttachableTestUrlMailable();

        await $mailable->build();

        self::assertSame(
            shape(
                'file' => 'https://example.com/file.pdf',
                'options' => shape(
                    'as' => 'example.pdf',
                    'mime' => 'application/pdf',
                ),
            ),
            $mailable->attachments[0],
        );
    }

    public async function testFromUploadedFileMethod(): Awaitable<void> {
        $mailable = new AttachableTestUploadedFileMailable();

        await $mailable->build();

        self::assertSame(
            shape(
                'data' => 'content',
                'name' => 'example.pdf',
                'options' => shape('mime' => 'application/pdf'),
            ),
            $mailable->rawAttachments[0],
        );
    }
}

final class AttachableTestInvoiceAttachable implements Attachable {
    // Stands in for upstream's fromInvoice macro.
    public static function fromInvoice(string $name): Attachment {
        return Attachment::fromData(() ==> 'pdf content', $name);
    }

    public function toMailAttachment(): Attachment {
        return self::fromInvoice('foo')
            ->as('bar')
            ->withMime('image/jpeg');
    }
}

final class AttachableTestNotification {
    public vec<mixed> $pathArgs = vec[];
    public vec<mixed> $dataArgs = vec[];

    public function withPathAttachment(vec<mixed> $args): void {
        $this->pathArgs = $args;
    }

    public function withDataAttachment(vec<mixed> $args): void {
        $this->dataArgs = $args;
    }
}

final class AttachableTestPathAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return Attachment::fromPath('foo.jpg')
            ->as('bar')
            ->withMime('text/css');
    }
}

final class AttachableTestDataAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return Attachment::fromData(() ==> 'expected attachment body', 'bar')
            ->withMime('text/css');
    }
}

final class AttachableTestUrlAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return Attachment::fromUrl('https://example.com/file.pdf')
            ->as('example.pdf')
            ->withMime('application/pdf');
    }
}

final class AttachableTestUrlMailable extends Mailable {
    <<__Override>>
    public async function build(): Awaitable<void> {
        $this->attach(new AttachableTestUrlAttachable());
    }
}

final class AttachableTestUploadedFileAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return Attachment::fromUploadedFile(
            File::createWithContent('example.pdf', 'content')
                ->mimeType('application/pdf'),
        );
    }
}

final class AttachableTestUploadedFileMailable extends Mailable {
    <<__Override>>
    public async function build(): Awaitable<void> {
        $this->attach(new AttachableTestUploadedFileAttachable());
    }
}

<<__EntryPoint>>
async function laravel_mail_attachable_test(): Awaitable<void> {
    await (new AttachableTest())->run();
}
