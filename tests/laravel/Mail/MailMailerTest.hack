namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\{Regex, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Mime\Address;
use type Illuminate\Contracts\Mail\MailView;
use type Illuminate\Mail\{Mailable, MailEvent, Mailer, Message};
use type Illuminate\Mail\Events\{MessageSending, MessageSent};
use type Illuminate\Mail\Transport\ArrayTransport;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Mail/MailMailerTest.php.
 *
 * There is no view factory: the mailer takes no factory, and the views
 * Laravel names ('foo', ['foo', 'bar'], ['html' => ..., 'text' => ...])
 * are MailView callbacks that render the strings the view factory doubles
 * returned. MailViews has no list form, so Laravel's ['foo', 'bar'] in
 * testMailerSendSendsMessageWithProperPlainViewContent is written as the
 * html/text shape, like its WhenExplicit twin. HtmlString views are callbacks returning the string. send()
 * is async and its view data is a dict, so Laravel's ['data'] filler list
 * is left out. A rejected address throws from the awaited send().
 * Symfony's Address rejects control characters in its constructor, the
 * first of the two messages Laravel accepts.
 *
 * Left out:
 * - testMacroable: macros are not ported (no runtime magic in Hack).
 */
final class MailMailerTest extends TestCase {
    public async function testMailerSendSendsMessageWithProperViewContent(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );

        self::assertStringContainsString(
            'rendered.view',
            ($sentMessage as nonnull)->toString(),
        );
    }

    public async function testMailerSendSendsMessageWithCcAndBccRecipients(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')
                    ->cc('dries@laravel.com')
                    ->bcc('james@laravel.com')
                    ->from('hello@laravel.com');
            },
        );
        $sentMessage as nonnull;

        $recipients = Vec\map(
            $sentMessage->getEnvelope()->getRecipients(),
            $recipient ==> $recipient->getAddress(),
        );

        self::assertStringContainsString(
            'rendered.view',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'dries@laravel.com',
            $sentMessage->toString(),
        );
        self::assertStringNotContainsString(
            'james@laravel.com',
            $sentMessage->toString(),
        );
        self::assertContains('james@laravel.com', $recipients);
    }

    public async function testMailerSendSendsMessageWithProperViewContentUsingHtmlStrings(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape(
                'html' => self::view('<p>Hello Laravel</p>'),
                'text' => self::view('Hello World'),
            ),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );
        $sentMessage as nonnull;

        self::assertStringContainsString(
            '<p>Hello Laravel</p>',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'Hello World',
            $sentMessage->toString(),
        );
    }

    public async function testMailerSendSendsMessageWithProperViewContentUsingStringCallbacks(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape(
                'html' => async (dict<string, mixed> $data) ==> {
                    self::assertInstanceOf(
                        Message::class,
                        $data['message'] ?? null,
                    );

                    return '<p>Hello Laravel</p>';
                },
                'text' => async (dict<string, mixed> $data) ==> {
                    self::assertInstanceOf(
                        Message::class,
                        $data['message'] ?? null,
                    );

                    return 'Hello World';
                },
            ),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );
        $sentMessage as nonnull;

        self::assertStringContainsString(
            '<p>Hello Laravel</p>',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'Hello World',
            $sentMessage->toString(),
        );
    }

    public async function testMailerSendSendsMessageWithProperViewContentUsingHtmlMethod(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->html('<p>Hello World</p>', $message ==> {
            $message->to('taylor@laravel.com')->from('hello@laravel.com');
        });

        self::assertStringContainsString(
            '<p>Hello World</p>',
            ($sentMessage as nonnull)->toString(),
        );
    }

    public async function testMailerSendSendsMessageWithProperPlainViewContent(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape(
                'html' => self::view('rendered.view'),
                'text' => self::view('rendered.plain'),
            ),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );

        self::assertPlainAndHtmlParts(($sentMessage as nonnull)->toString());
    }

    public async function testMailerSendSendsMessageWithProperPlainViewContentWhenExplicit(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send(
            shape(
                'html' => self::view('rendered.view'),
                'text' => self::view('rendered.plain'),
            ),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );

        self::assertPlainAndHtmlParts(($sentMessage as nonnull)->toString());
    }

    public async function testToAllowsEmailAndName(): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->to('taylor@laravel.com', 'Taylor Otwell')
            ->send(new MailMailerTestMail());

        $recipients = ($sentMessage as nonnull)->getEnvelope()->getRecipients();
        self::assertCount(1, $recipients);
        self::assertSame('taylor@laravel.com', $recipients[0]->getAddress());
        self::assertSame('Taylor Otwell', $recipients[0]->getName());
    }

    public async function testMailerRejectsAddressesContainingLineBreaks(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $mailer->send(
                shape('html' => self::view('rendered.view')),
                dict[],
                $message ==> {
                    $message
                        ->to("\"foo\r\nBcc: victim@example.com\"@example.com")
                        ->from('hello@laravel.com');
                },
            ),
            'Email addresses may not contain line break characters.',
        );
    }

    public async function testMailerRejectsSymfonyAddressesContainingLineBreaks(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        try {
            await $mailer->send(
                shape('html' => self::view('rendered.view')),
                dict[],
                $message ==> {
                    $message->to(new Address(
                        "\"foo\r\nBcc: victim@example.com\"@example.com",
                    ))
                        ->from('hello@laravel.com');
                },
            );

            self::fail('Expected InvalidArgumentException was not thrown.');
        } catch (\InvalidArgumentException $e) {
            self::assertContains(
                $e->getMessage(),
                vec[
                    'Email address contains control characters.',
                    'Email addresses may not contain line break characters.',
                ],
            );
        }
    }

    public async function testGlobalFromIsRespectedOnAllMessages(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());
        $mailer->alwaysFrom('hello@laravel.com');

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com');
            },
        );
        $sentMessage as nonnull;

        self::assertSame(
            'taylor@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertSame(
            'hello@laravel.com',
            $sentMessage->getEnvelope()->getSender()->getAddress(),
        );
    }

    public async function testGlobalReplyToIsRespectedOnAllMessages(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());
        $mailer->alwaysReplyTo('taylor@laravel.com', 'Taylor Otwell');

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('dries@laravel.com')->from('hello@laravel.com');
            },
        );
        $sentMessage as nonnull;

        self::assertSame(
            'dries@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertStringContainsString(
            'Reply-To: Taylor Otwell <taylor@laravel.com>',
            $sentMessage->toString(),
        );
    }

    public async function testGlobalToIsRespectedOnAllMessages(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());
        $mailer->alwaysTo('taylor@laravel.com', 'Taylor Otwell');

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->from('hello@laravel.com');
                $message->to('nuno@laravel.com');
                $message->cc('dries@laravel.com');
                $message->bcc('james@laravel.com');
            },
        );
        $sentMessage as nonnull;

        $recipients = Vec\map(
            $sentMessage->getEnvelope()->getRecipients(),
            $recipient ==> $recipient->getAddress(),
        );
        $string = $sentMessage->toString();

        self::assertSame(
            'taylor@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertFalse(Regex\matches($string, re'/^To: nuno@laravel.com/m'));
        self::assertFalse(
            Regex\matches($string, re'/^Cc: dries@laravel.com/m'),
        );
        self::assertTrue(
            Regex\matches($string, re'/^X-To: nuno@laravel.com/m'),
        );
        self::assertTrue(
            Regex\matches($string, re'/^X-Cc: dries@laravel.com/m'),
        );
        self::assertTrue(
            Regex\matches($string, re'/^X-Bcc: james@laravel.com/m'),
        );
        self::assertNotContains('nuno@laravel.com', $recipients);
        self::assertNotContains('dries@laravel.com', $recipients);
        self::assertNotContains('james@laravel.com', $recipients);
    }

    public async function testGlobalReturnPathIsRespectedOnAllMessages(
    ): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());
        $mailer->alwaysReturnPath('taylorotwell@gmail.com');

        $sentMessage = await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );

        self::assertStringContainsString(
            'Return-Path: <taylorotwell@gmail.com>',
            ($sentMessage as nonnull)->toString(),
        );
    }

    public async function testEventsAreDispatched(): Awaitable<void> {
        $events = new EventFake<MailEvent>();

        $mailer = new Mailer('array', new ArrayTransport(), $events);

        await $mailer->send(
            shape('html' => self::view('rendered.view')),
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com')->from('hello@laravel.com');
            },
        );

        $events->assertDispatchedOnce<MessageSending>();
        $events->assertDispatchedOnce<MessageSent>();
    }

    // A view that renders the given contents, as the view factory doubles.
    private static function view(string $contents): MailView {
        return async $_ ==> $contents;
    }

    private static function assertPlainAndHtmlParts(string $message): void {
        self::assertStringContainsString(
            "Content-Type: text/html; charset=utf-8\r\n".
            "Content-Transfer-Encoding: quoted-printable\r\n".
            "\r\n".
            'rendered.view',
            $message,
        );

        self::assertStringContainsString(
            "Content-Type: text/plain; charset=utf-8\r\n".
            "Content-Transfer-Encoding: quoted-printable\r\n".
            "\r\n".
            'rendered.plain',
            $message,
        );
    }
}

final class MailMailerTestMail extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->view(async $_ ==> 'rendered.view')
            ->from('hello@laravel.com');
    }
}

<<__EntryPoint>>
async function laravel_mail_mailer_test(): Awaitable<void> {
    await (new MailMailerTest())->run();
}
