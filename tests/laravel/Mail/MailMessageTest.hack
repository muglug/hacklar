namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Mime\{Address, Email};
use type Illuminate\Contracts\Mail\Attachable;
use type Illuminate\Mail\{Attachment, Message};

/**
 * Port of laravel/framework tests/Mail/MailMessageTest.php.
 *
 * Symfony's Email and Address are HackCompat\Mime's. The anonymous
 * Attachable classes become the named MailMessageTest* classes below,
 * which take the fixture path. to() takes an ['address' => 'name'] dict
 * for Laravel's associative array. assertStringStartsWith is written as
 * Str\starts_with. Nothing is left out.
 */
final class MailMessageTest extends TestCase {
    private Message $message;

    public function __construct() {
        $this->message = new Message(new Email());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->message = new Message(new Email());
    }

    public function testFromMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->from('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getFrom()[0],
        );
    }

    public function testSenderMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->sender('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getSender(),
        );
    }

    public function testReturnPathMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->returnPath('foo@bar.baz'),
        );
        self::assertEquals(
            new Address('foo@bar.baz'),
            $this->message->getSymfonyMessage()->getReturnPath(),
        );
    }

    public function testToMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->to('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getTo()[0],
        );

        self::assertSame(
            $this->message,
            $this->message->to(dict['bar@bar.baz' => 'Bar']),
        );
        self::assertEquals(
            new Address('bar@bar.baz', 'Bar'),
            $this->message->getSymfonyMessage()->getTo()[0],
        );
    }

    public function testToMethodWithOverride(): void {
        self::assertSame(
            $this->message,
            $this->message->to('foo@bar.baz', 'Foo', true),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getTo()[0],
        );
    }

    public function testCcMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->cc('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getCc()[0],
        );
    }

    public function testBccMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->bcc('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getBcc()[0],
        );
    }

    public function testReplyToMethod(): void {
        self::assertSame(
            $this->message,
            $this->message->replyTo('foo@bar.baz', 'Foo'),
        );
        self::assertEquals(
            new Address('foo@bar.baz', 'Foo'),
            $this->message->getSymfonyMessage()->getReplyTo()[0],
        );
    }

    public function testSubjectMethod(): void {
        self::assertSame($this->message, $this->message->subject('foo'));
        self::assertSame(
            'foo',
            $this->message->getSymfonyMessage()->getSubject(),
        );
    }

    public function testPriorityMethod(): void {
        self::assertSame($this->message, $this->message->priority(1));
        self::assertEquals(
            1,
            $this->message->getSymfonyMessage()->getPriority(),
        );
    }

    public function testBasicAttachment(): void {
        $path = __DIR__.'/foo.jpg';
        \file_put_contents($path, 'expected attachment body');

        $this->message
            ->attach($path, shape('as' => 'bar.jpg', 'mime' => 'image/png'));

        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('expected attachment body', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=bar.jpg', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: attachment; name=bar.jpg; filename=bar.jpg',
            $headers[2],
        );

        \unlink($path);
    }

    public function testDataAttachment(): void {
        $this->message->attachData(
            'expected attachment body',
            'foo.jpg',
            shape('mime' => 'image/png'),
        );

        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('expected attachment body', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=foo.jpg', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: attachment; name=foo.jpg; filename=foo.jpg',
            $headers[2],
        );
    }

    public function testItAttachesFilesViaAttachableContractFromPath(): void {
        $path = __DIR__.'/foo.jpg';
        \file_put_contents($path, 'expected attachment body');

        $this->message->attach(
            new MailMessageTestPathAttachable($path, 'bar.jpg', 'image/png'),
        );

        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('expected attachment body', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=bar.jpg', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: attachment; name=bar.jpg; filename=bar.jpg',
            $headers[2],
        );

        \unlink($path);
    }

    public function testItAttachesFilesViaAttachableContractFromData(): void {
        $this->message->attach(
            new MailMessageTestDataAttachable('expected attachment body'),
        );

        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('expected attachment body', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=foo.jpg', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: attachment; name=foo.jpg; filename=foo.jpg',
            $headers[2],
        );
    }

    public function testEmbedPath(): void {
        $path = __DIR__.'/foo.jpg';
        \file_put_contents($path, 'bar');

        $cid = $this->message->embed($path);

        self::assertTrue(Str\starts_with($cid, 'cid:'));
        $contentId = \Illuminate\Support\Str::after($cid, 'cid:');
        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('bar', $attachment->getBody());
        self::assertSame($contentId, $attachment->getContentId());
        self::assertStringContainsString(
            'Content-Type: image/jpeg',
            $headers[0],
        );
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertStringContainsString(
            'Content-Disposition: inline',
            $headers[2],
        );

        \unlink($path);
    }

    public function testDataEmbed(): void {
        $cid = $this->message->embedData('bar', 'foo.jpg', 'image/png');

        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertTrue(Str\starts_with($cid, 'cid:'));
        $contentId = \Illuminate\Support\Str::after($cid, 'cid:');
        self::assertSame($contentId, $attachment->getContentId());
        self::assertSame('bar', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=foo.jpg', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: inline; name=foo.jpg; filename=foo.jpg',
            $headers[2],
        );
    }

    public function testItEmbedsFilesViaAttachableContractFromPath(): void {
        $path = __DIR__.'/foo.jpg';
        \file_put_contents($path, 'bar');

        $cid = $this->message->embed(
            new MailMessageTestPathAttachable($path, 'baz', 'image/png'),
        );

        self::assertTrue(Str\starts_with($cid, 'cid:'));
        $contentId = \Illuminate\Support\Str::after($cid, 'cid:');
        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame($contentId, $attachment->getContentId());
        self::assertSame('bar', $attachment->getBody());
        self::assertSame('Content-Type: image/png; name=baz', $headers[0]);
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertSame(
            'Content-Disposition: inline; name=baz; filename=baz',
            $headers[2],
        );

        \unlink($path);
    }

    public function testItEmbedsFilesViaAttachableContractFromData(): void {
        $cid = $this->message->embed(new MailMessageTestDataAttachable('bar'));

        self::assertTrue(Str\starts_with($cid, 'cid:'));
        $contentId = \Illuminate\Support\Str::after($cid, 'cid:');
        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame($contentId, $attachment->getContentId());
        self::assertSame('bar', $attachment->getBody());
        self::assertStringContainsString(
            'Content-Type: image/png',
            $headers[0],
        );
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertStringContainsString(
            'Content-Disposition: inline',
            $headers[2],
        );
    }

    public function testItGeneratesARandomNameWhenAttachableHasNone(): void {
        $path = __DIR__.'/foo.jpg';
        \file_put_contents($path, 'bar');

        $cid = $this->message->embed(new MailMessageTestPathAttachable($path));

        self::assertTrue(Str\starts_with($cid, 'cid:'));
        $contentId = \Illuminate\Support\Str::after($cid, 'cid:');
        $attachment = $this->message->getSymfonyMessage()->getAttachments()[0];
        self::assertSame($contentId, $attachment->getContentId());
        $headers = $attachment->getPreparedHeaders()->toArray();
        self::assertSame('bar', $attachment->getBody());
        self::assertStringContainsString(
            'Content-Type: image/jpeg',
            $headers[0],
        );
        self::assertSame('Content-Transfer-Encoding: base64', $headers[1]);
        self::assertStringContainsString(
            'Content-Disposition: inline',
            $headers[2],
        );

        \unlink($path);
    }
}

// An attachable for a file path, with an optional name and mime type.
final class MailMessageTestPathAttachable implements Attachable {
    public function __construct(
        private string $path,
        private ?string $as = null,
        private ?string $mime = null,
    ) {}

    public function toMailAttachment(): Attachment {
        $attachment = Attachment::fromPath($this->path);
        if ($this->as is nonnull) $attachment->as($this->as);
        if ($this->mime is nonnull) $attachment->withMime($this->mime);
        return $attachment;
    }
}

// An attachable for in-memory data named foo.jpg, as image/png.
final class MailMessageTestDataAttachable implements Attachable {
    public function __construct(private string $data) {}

    public function toMailAttachment(): Attachment {
        $data = $this->data;
        return Attachment::fromData(() ==> $data, 'foo.jpg')
            ->withMime('image/png');
    }
}

<<__EntryPoint>>
async function laravel_mail_message_test(): Awaitable<void> {
    await (new MailMessageTest())->run();
}
