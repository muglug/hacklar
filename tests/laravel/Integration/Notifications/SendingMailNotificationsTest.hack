namespace Hacklar\Test\Laravel\Integration\Notifications;

use namespace HH\Lib\{Dict, Vec};
use type HackCompat\Mime\{Address, Email};
use type HackCompat\Notifications\NotifiableEntity;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Mail\{Mailable, MailEvent, MailManager};
use type Illuminate\Mail\Events\MessageSending;
use type Illuminate\Mail\Mailables\{Content, Envelope};
use type Illuminate\Mail\Transport\ArrayTransport;
use type Illuminate\Notifications\{
    ChannelManager,
    Notification,
    RoutesNotifications,
};
use type Illuminate\Notifications\Messages\MailMessage;

/**
 * Port of laravel/framework
 * tests/Integration/Notifications/SendingMailNotificationsTest.php.
 *
 * The users are plain notifiables (RoutesNotifications) rather than
 * database rows, and notifications are sent through a ChannelManager over
 * a container whose mail factory is a MailManager with the 'array' and
 * 'foo' array mailers. Event::listen(MessageSending) is the manager's
 * typed dispatcher. A MailMessage without a view renders through
 * HackCompat\Notifications\NotificationMail, as there is no Markdown
 * renderer. testMailIsSentToNamedAddress sends a real message: the
 * channel turns the mixed named and unnamed route into an address map,
 * where Laravel pins the handoff with a Message double. Notification ids
 * are fixed strings rather than Str::uuid().
 *
 * Left out:
 * - testMailIsSentWithCustomTheme, testMailUsesDefaultThemeWhenNoneIsGiven:
 *   mail themes belong to the Markdown renderer, which is not ported.
 * - testMailIsSentUsingMailMessageWithHtmlAndPlain,
 *   testMailIsSentUsingMailMessageWithHtmlOnly,
 *   testMailIsSentUsingMailMessageWithPlainOnly: Blade view fixtures
 *   (views are typed XHP classes here).
 */
final class SendingMailNotificationsTest extends TestCase {
    private ?MailManager $mail = null;
    private ?ChannelManager $notifications = null;
    private dict<string, mixed> $sendingData = dict[];

    <<__Override>>
    protected function setUp(): void {
        $container = new Container();
        $this->sendingData = dict[];
        $events = new Dispatcher<MailEvent>();
        $events->listen(async $event ==> {
            if ($event is MessageSending) $this->sendingData = $event->data;
        });
        $mail = new MailManager(
            $container,
            shape(
                'default' => 'array',
                'from' => shape('address' => 'hello@example.com'),
                'mailers' => dict[
                    'array' => shape('transport' => 'array'),
                    'foo' => shape('transport' => 'array'),
                ],
            ),
            $events,
        );
        $container->instance<\Illuminate\Contracts\Mail\Factory>($mail);
        Container::setInstance($container);
        $this->mail = $mail;
        $this->notifications = new ChannelManager($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    private function send(
        NotifiableEntity $user,
        Notification $notification,
    ): Awaitable<void> {
        return ($this->notifications as nonnull)->send($user, $notification);
    }

    public async function testMailIsSent(): Awaitable<void> {
        $notification = new TestMailNotification();
        $notification->id = 'a6b5d2b8-0b8f-4f4e-9a0e-6c7f5f2b6e11';

        $user = new NotifiableUser('taylor@laravel.com');

        await $this->send($user, $notification);

        $message = $this->sentMessage('foo');

        self::assertSame(
            vec[tuple('taylor@laravel.com', '')],
            self::addresses($message->getTo()),
        );
        self::assertSame(
            vec[tuple('cc@deepblue.com', 'cc')],
            self::addresses($message->getCc()),
        );
        self::assertSame(
            vec[tuple('bcc@deepblue.com', 'bcc')],
            self::addresses($message->getBcc()),
        );
        self::assertSame(
            vec[tuple('jack@deepblue.com', 'Jacques Mayol')],
            self::addresses($message->getFrom()),
        );
        self::assertSame(
            vec[tuple('jack@deepblue.com', 'Jacques Mayol')],
            self::addresses($message->getReplyTo()),
        );
        self::assertSame('Test Mail Notification', $message->getSubject());
        self::assertSame(1, $message->getPriority());
        self::assertStringContainsString(
            'The introduction to the notification.',
            $message->getHtmlBody() ?? '',
        );
        self::assertStringContainsString(
            'The introduction to the notification.',
            $message->getTextBody() ?? '',
        );

        self::assertEquals(
            dict[
                '__laravel_notification_id' => $notification->id,
                '__laravel_notification' => TestMailNotification::class,
                '__laravel_notification_queued' => false,
            ],
            Dict\select_keys(
                $this->sendingData,
                vec[
                    '__laravel_notification_id',
                    '__laravel_notification',
                    '__laravel_notification_queued',
                ],
            ),
        );
        self::assertEquals(
            ($notification->toMail($user) as MailMessage)->toArray(),
            Dict\filter_keys(
                $this->sendingData,
                $key ==> !\HH\Lib\C\contains(
                    vec[
                        'message',
                        'mailer',
                        '__laravel_notification_id',
                        '__laravel_notification',
                        '__laravel_notification_queued',
                    ],
                    $key,
                ),
            ),
        );
    }

    public async function testMailIsSentToNamedAddress(): Awaitable<void> {
        $user = new NotifiableUserWithNamedAddress(
            'taylor@laravel.com',
            'Taylor Otwell',
        );

        await $this->send($user, new TestMailNotificationWithSubject());

        $message = $this->sentMessage();

        self::assertSame(
            vec[
                tuple('taylor@laravel.com', 'Taylor Otwell'),
                tuple('foo_taylor@laravel.com', ''),
            ],
            self::addresses($message->getTo()),
        );
        self::assertSame('mail custom subject', $message->getSubject());
    }

    public async function testMailIsSentWithSubject(): Awaitable<void> {
        $notification = new TestMailNotificationWithSubject();
        $notification->id = 'b1c2d3e4-0000-4000-8000-000000000001';

        await $this->send(
            new NotifiableUser('taylor@laravel.com'),
            $notification,
        );

        $message = $this->sentMessage();

        self::assertSame(
            vec[tuple('taylor@laravel.com', '')],
            self::addresses($message->getTo()),
        );
        self::assertSame('mail custom subject', $message->getSubject());
    }

    public async function testMailIsSentToMultipleAddresses(): Awaitable<void> {
        $notification = new TestMailNotificationWithSubject();
        $notification->id = 'b1c2d3e4-0000-4000-8000-000000000002';

        await $this->send(
            new NotifiableUserWithMultipleAddresses('taylor@laravel.com'),
            $notification,
        );

        $message = $this->sentMessage();

        self::assertSame(
            vec[
                tuple('foo_taylor@laravel.com', ''),
                tuple('bar_taylor@laravel.com', ''),
            ],
            self::addresses($message->getTo()),
        );
        self::assertSame('mail custom subject', $message->getSubject());
    }

    public async function testMailIsSentUsingMailable(): Awaitable<void> {
        await $this->send(
            new NotifiableUser('taylor@laravel.com'),
            new TestMailNotificationWithMailable(),
        );

        $message = $this->sentMessage();

        self::assertSame(
            vec[tuple('taylor@laravel.com', '')],
            self::addresses($message->getTo()),
        );
        self::assertSame('Mailable Subject', $message->getSubject());
        self::assertStringContainsString(
            'mailable body',
            $message->getHtmlBody() ?? '',
        );
    }

    private function sentMessage(string $mailer = 'array'): Email {
        $transport = ($this->mail as nonnull)->mailer($mailer)
            ->getSymfonyTransport() as ArrayTransport;
        $messages = $transport->messages()->all();
        self::assertCount(1, $messages);
        return \HH\Lib\C\firstx($messages)->getOriginalMessage();
    }

    private static function addresses(
        vec<Address> $addresses,
    ): vec<(string, string)> {
        return Vec\map(
            $addresses,
            $address ==> tuple($address->getAddress(), $address->getName()),
        );
    }
}

<<
    __ConsistentConstruct,
    __Sealed(
        NotifiableUserWithNamedAddress::class,
        NotifiableUserWithMultipleAddresses::class,
    ),
>>
class NotifiableUser implements NotifiableEntity {
    use RoutesNotifications;

    public function __construct(
        public string $email,
        public string $name = '',
    ) {}

    public function routeNotificationForMail(
        ?Notification $_notification,
    ): mixed {
        return $this->email;
    }
}

final class NotifiableUserWithNamedAddress extends NotifiableUser {
    <<__Override>>
    public function routeNotificationForMail(
        ?Notification $_notification,
    ): mixed {
        return dict[
            $this->email => $this->name,
            0 => 'foo_'.$this->email,
        ];
    }
}

final class NotifiableUserWithMultipleAddresses extends NotifiableUser {
    <<__Override>>
    public function routeNotificationForMail(
        ?Notification $_notification,
    ): mixed {
        return vec['foo_'.$this->email, 'bar_'.$this->email];
    }
}

final class TestMailNotification extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }

    <<__Override>>
    public function toMail(NotifiableEntity $_notifiable): mixed {
        return (new MailMessage())
            ->priority(1)
            ->cc('cc@deepblue.com', 'cc')
            ->bcc('bcc@deepblue.com', 'bcc')
            ->from('jack@deepblue.com', 'Jacques Mayol')
            ->replyTo('jack@deepblue.com', 'Jacques Mayol')
            ->line('The introduction to the notification.')
            ->mailer('foo');
    }
}

final class TestMailNotificationWithSubject extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }

    <<__Override>>
    public function toMail(NotifiableEntity $_notifiable): mixed {
        return (new MailMessage())
            ->subject('mail custom subject')
            ->line('The introduction to the notification.');
    }
}

final class TestMailNotificationWithMailable extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }

    <<__Override>>
    public function toMail(NotifiableEntity $_notifiable): mixed {
        return new TestNotificationMailable();
    }
}

final class TestNotificationMailable extends Mailable {
    <<__Override>>
    public function envelope(): ?Envelope {
        return new Envelope(
            null,
            vec['taylor@laravel.com'],
            vec[],
            vec[],
            vec[],
            'Mailable Subject',
        );
    }

    <<__Override>>
    public function content(): ?Content {
        return new Content(null, null, null, dict[], 'mailable body');
    }
}

<<__EntryPoint>>
async function laravel_integration_notifications_sending_mail_notifications_test(
): Awaitable<void> {
    await (new SendingMailNotificationsTest())->run();
}
