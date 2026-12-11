namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Mail\Attachable;
use type Illuminate\Mail\Attachment;
use type Illuminate\Notifications\Messages\MailMessage;

/**
 * Port of laravel/framework tests/Notifications/NotificationMailMessageTest.php.
 *
 * Hack differences:
 * - Views are MailView callbacks in a MailViews shape: view() sets the HTML
 *   view and text() the plain one, so the view tests check the shape's
 *   html and text entries.
 * - Metadata values are strings ('1').
 * - when() and unless() callbacks change the message in place; Laravel's
 *   returning variants return the message, which is the same.
 * - Attachables are fixture classes in place of anonymous classes, and
 *   attachMany() takes a dict whose integer keys hold paths or attachables.
 * - Disk reads are asynchronous, so attachFromStorage() and
 *   attachFromStorageDisk() record a storage attachment the mail channel
 *   reads into rawAttachments when it sends; the storage cases check the
 *   recorded attachments rather than the read contents.
 */
final class NotificationMailMessageTest extends TestCase {
    public function testItAttachesFilesFromStorage(): void {
        $message = new MailMessage();
        $message->attachFromStorage('invoices/1.pdf', 'invoice.pdf');

        self::assertCount(1, $message->diskAttachments);
        self::assertNull($message->diskAttachments[0]['disk']);
        self::assertSame(
            'invoices/1.pdf',
            $message->diskAttachments[0]['path'],
        );
        self::assertSame('invoice.pdf', $message->diskAttachments[0]['name']);
    }

    public function testItAttachesFilesFromStorageDisk(): void {
        $message = new MailMessage();
        $message->attachFromStorageDisk(
            's3',
            'reports/report.txt',
            'monthly-report.txt',
            shape('mime' => 'text/plain'),
        );

        self::assertCount(1, $message->diskAttachments);
        $attachment = $message->diskAttachments[0];
        self::assertSame('s3', $attachment['disk']);
        self::assertSame('monthly-report.txt', $attachment['name']);
        self::assertSame('text/plain', $attachment['options']['mime'] ?? null);

        $message->attach(Attachment::fromStorageDisk('s3', 'a/b.txt'));
        self::assertSame('b.txt', $message->diskAttachments[1]['name']);
    }

    public function testTemplate(): void {
        $message = new MailMessage();
        self::assertSame('notifications::email', $message->markdown);

        $message->template('notifications::foo');
        self::assertSame('notifications::foo', $message->markdown);
    }

    public function testHtmlAndPlainView(): void {
        $message = new MailMessage();
        self::assertNull($message->view);
        self::assertSame(dict[], $message->viewData);

        $message->view(async $_ ==> 'foo')
            ->text(async $_ ==> 'bar', dict['foo' => 'bar']);

        $view = $message->view as nonnull;
        self::assertNotNull($view['html'] ?? null);
        self::assertNotNull($view['text'] ?? null);
        self::assertSame(dict['foo' => 'bar'], $message->viewData);
    }

    public function testHtmlView(): void {
        $message = new MailMessage();
        self::assertNull($message->view);
        self::assertSame(dict[], $message->viewData);

        $message->view(async $_ ==> 'foo', dict['foo' => 'bar']);

        $view = $message->view as nonnull;
        self::assertNotNull($view['html'] ?? null);
        self::assertNull($view['text'] ?? null);
        self::assertSame(dict['foo' => 'bar'], $message->viewData);
    }

    public function testPlainView(): void {
        $message = new MailMessage();
        self::assertNull($message->view);
        self::assertSame(dict[], $message->viewData);

        $message->text(async $_ ==> 'foo', dict['foo' => 'bar']);

        $view = $message->view as nonnull;
        self::assertNull($view['html'] ?? null);
        self::assertNotNull($view['text'] ?? null);
        self::assertSame(dict['foo' => 'bar'], $message->viewData);
    }

    public function testCcIsSetCorrectly(): void {
        $message = new MailMessage();
        $message->cc('test@example.com');
        self::assertSame(vec[tuple('test@example.com', null)], $message->cc);

        $message = new MailMessage();
        $message->cc('test@example.com')->cc('test@example.com', 'Test');
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->cc,
        );

        $message = new MailMessage();
        $message->cc(
            dict['0' => 'test@example.com', 'Test' => 'test@example.com'],
        );
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->cc,
        );

        $message = new MailMessage();
        $message->cc('test@example.com', 'Test')
            ->cc(vec['test@example.com', 'test2@example.com']);
        self::assertSame(
            vec[
                tuple('test@example.com', 'Test'),
                tuple('test@example.com', null),
                tuple('test2@example.com', null),
            ],
            $message->cc,
        );
    }

    public function testBccIsSetCorrectly(): void {
        $message = new MailMessage();
        $message->bcc('test@example.com');
        self::assertSame(vec[tuple('test@example.com', null)], $message->bcc);

        $message = new MailMessage();
        $message->bcc('test@example.com')->bcc('test@example.com', 'Test');
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->bcc,
        );

        $message = new MailMessage();
        $message->bcc(
            dict['0' => 'test@example.com', 'Test' => 'test@example.com'],
        );
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->bcc,
        );

        $message = new MailMessage();
        $message->bcc('test@example.com', 'Test')
            ->bcc(vec['test@example.com', 'test2@example.com']);
        self::assertSame(
            vec[
                tuple('test@example.com', 'Test'),
                tuple('test@example.com', null),
                tuple('test2@example.com', null),
            ],
            $message->bcc,
        );
    }

    public function testReplyToIsSetCorrectly(): void {
        $message = new MailMessage();
        $message->replyTo('test@example.com');
        self::assertSame(
            vec[tuple('test@example.com', null)],
            $message->replyTo,
        );

        $message = new MailMessage();
        $message->replyTo('test@example.com')
            ->replyTo('test@example.com', 'Test');
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->replyTo,
        );

        $message = new MailMessage();
        $message->replyTo(
            dict['0' => 'test@example.com', 'Test' => 'test@example.com'],
        );
        self::assertSame(
            vec[
                tuple('test@example.com', null),
                tuple('test@example.com', 'Test'),
            ],
            $message->replyTo,
        );

        $message = new MailMessage();
        $message->replyTo('test@example.com', 'Test')
            ->replyTo(vec['test@example.com', 'test2@example.com']);
        self::assertSame(
            vec[
                tuple('test@example.com', 'Test'),
                tuple('test@example.com', null),
                tuple('test2@example.com', null),
            ],
            $message->replyTo,
        );
    }

    public function testMetadataIsSetCorrectly(): void {
        $message = new MailMessage();
        $message->metadata('origin', 'test-suite');
        $message->metadata('user_id', '1');

        self::assertArrayHasKey('origin', $message->metadata);
        self::assertSame('test-suite', $message->metadata['origin'] ?? null);
        self::assertArrayHasKey('user_id', $message->metadata);
        self::assertSame('1', $message->metadata['user_id'] ?? null);
    }

    public function testTagIsSetCorrectly(): void {
        $message = new MailMessage();
        $message->tag('test');

        self::assertContains('test', $message->tags);
    }

    public function testCallbackIsSetCorrectly(): void {
        $callback = (\HackCompat\Mime\Email $_) ==> {};
        $message = new MailMessage();
        $message->withSymfonyMessage($callback);

        self::assertSame(vec[$callback], $message->callbacks);
    }

    public function testWhenCallback(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertTrue($condition);
            $mailMessage->cc('cc@example.com');
        };

        $message = new MailMessage();
        $message->when(true, $callback);
        self::assertSame(vec[tuple('cc@example.com', null)], $message->cc);

        $message = new MailMessage();
        $message->when(false, $callback);
        self::assertSame(vec[], $message->cc);
    }

    public function testWhenCallbackWithReturn(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertTrue($condition);
            return $mailMessage->cc('cc@example.com');
        };

        $message = new MailMessage();
        $message->when(true, $callback)->bcc('bcc@example.com');
        self::assertSame(vec[tuple('cc@example.com', null)], $message->cc);
        self::assertSame(vec[tuple('bcc@example.com', null)], $message->bcc);

        $message = new MailMessage();
        $message->when(false, $callback)->bcc('bcc@example.com');
        self::assertSame(vec[], $message->cc);
        self::assertSame(vec[tuple('bcc@example.com', null)], $message->bcc);
    }

    public function testWhenCallbackWithDefault(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertSame('truthy', $condition);
            $mailMessage->cc('truthy@example.com');
        };
        $default = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertEquals(0, $condition);
            $mailMessage->cc('zero@example.com');
        };

        $message = new MailMessage();
        $message->when('truthy', $callback, $default);
        self::assertSame(vec[tuple('truthy@example.com', null)], $message->cc);

        $message = new MailMessage();
        $message->when(0, $callback, $default);
        self::assertSame(vec[tuple('zero@example.com', null)], $message->cc);
    }

    public function testUnlessCallback(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertFalse($condition);
            $mailMessage->cc('test@example.com');
        };

        $message = new MailMessage();
        $message->unless(false, $callback);
        self::assertSame(vec[tuple('test@example.com', null)], $message->cc);

        $message = new MailMessage();
        $message->unless(true, $callback);
        self::assertSame(vec[], $message->cc);
    }

    public function testUnlessCallbackWithReturn(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertFalse($condition);
            return $mailMessage->cc('cc@example.com');
        };

        $message = new MailMessage();
        $message->unless(false, $callback)->bcc('bcc@example.com');
        self::assertSame(vec[tuple('cc@example.com', null)], $message->cc);
        self::assertSame(vec[tuple('bcc@example.com', null)], $message->bcc);

        $message = new MailMessage();
        $message->unless(true, $callback)->bcc('bcc@example.com');
        self::assertSame(vec[], $message->cc);
        self::assertSame(vec[tuple('bcc@example.com', null)], $message->bcc);
    }

    public function testUnlessCallbackWithDefault(): void {
        $callback = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertEquals(0, $condition);
            $mailMessage->cc('zero@example.com');
        };
        $default = (MailMessage $mailMessage, mixed $condition) ==> {
            self::assertSame('truthy', $condition);
            $mailMessage->cc('truthy@example.com');
        };

        $message = new MailMessage();
        $message->unless(0, $callback, $default);
        self::assertSame(vec[tuple('zero@example.com', null)], $message->cc);

        $message = new MailMessage();
        $message->unless('truthy', $callback, $default);
        self::assertSame(vec[tuple('truthy@example.com', null)], $message->cc);
    }

    public function testItAttachesFilesViaAttachableContractFromPath(): void {
        $message = new MailMessage();
        $message->attach(new PathAttachable());

        self::assertEquals(
            shape(
                'file' => '/foo.jpg',
                'options' => shape('as' => 'bar', 'mime' => 'image/png'),
            ),
            $message->attachments[0],
        );
    }

    public function testItAttachesFilesViaAttachableContractFromData(): void {
        $mailMessage = new MailMessage();
        $mailMessage->attach(new DataAttachable());

        self::assertEquals(
            shape(
                'data' => 'bar',
                'name' => 'foo.jpg',
                'options' => shape('mime' => 'image/png'),
            ),
            $mailMessage->rawAttachments[0],
        );
    }

    public function testItAttachesManyFiles(): void {
        $mailMessage = new MailMessage();

        $mailMessage->attachMany(dict[
            0 => new DataAttachable(),
            1 => '/path/to/forge.svg',
            '/path/to/vapor.svg' => shape(
                'as' => 'Logo.svg',
                'mime' => 'image/svg+xml',
            ),
        ]);

        self::assertEquals(
            vec[shape(
                'data' => 'bar',
                'name' => 'foo.jpg',
                'options' => shape('mime' => 'image/png'),
            )],
            $mailMessage->rawAttachments,
        );
        self::assertEquals(
            vec[
                shape('file' => '/path/to/forge.svg', 'options' => shape()),
                shape(
                    'file' => '/path/to/vapor.svg',
                    'options' => shape(
                        'as' => 'Logo.svg',
                        'mime' => 'image/svg+xml',
                    ),
                ),
            ],
            $mailMessage->attachments,
        );
    }
}

final class PathAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return
            Attachment::fromPath('/foo.jpg')->as('bar')->withMime('image/png');
    }
}

final class DataAttachable implements Attachable {
    public function toMailAttachment(): Attachment {
        return Attachment::fromData(() ==> 'bar', 'foo.jpg')
            ->withMime('image/png');
    }
}

<<__EntryPoint>>
async function laravel_notifications_mail_message_test(): Awaitable<void> {
    await (new NotificationMailMessageTest())->run();
}
