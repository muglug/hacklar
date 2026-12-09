namespace Hacklar\Test\Laravel\Integration\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Notifications\{NotifiableEntity, NotificationChannel};
use type HH\Lib\Ref;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Notifications\Dispatcher;
use type Illuminate\Contracts\Translation\HasLocalePreference;
use type Illuminate\Foundation\Application;
use type Illuminate\Notifications\{
    ChannelManager,
    Notification,
    RoutesNotifications,
};
use type Illuminate\Support\Facades\{
    Facade,
    Notification as NotificationFacade,
};
use type Illuminate\Translation\{ArrayLoader, Translator};

/**
 * Port of laravel/framework
 * tests/Integration/Notifications/SendingNotificationsWithLocaleTest.php.
 *
 * The application has an 'en' locale and a translator over an ArrayLoader
 * holding the JSON strings Laravel's test loads with setLoaded(). The mail
 * channel is a recording channel that renders the greeting
 * ({{ __('hi') }}) when the notification is sent, where Laravel renders a
 * mail message onto the array transport. The users are plain notifiables
 * (RoutesNotifications) rather than database models.
 *
 * Left out: testMailableIsSentWithSelectedLocale (a Mailable sent through
 * the mail channel; Mailable locales are covered by
 * Integration/Mail/RenderingMailWithLocaleTest and
 * SendingMailWithLocaleTest) and
 * testMailIsSentWithLocaleUpdatedListenersCalled (Carbon's localized
 * diffForHumans).
 */
final class SendingNotificationsWithLocaleTest extends TestCase {
    private ?Application $app = null;
    private Ref<vec<string>> $messages;

    public function __construct() {
        $this->messages = new Ref(vec[]);
    }

    <<__Override>>
    protected function setUp(): void {
        $app = new Application('/tmp');
        $app->setLocale('en');
        $loader = new ArrayLoader();
        $loader->addMessages('en', '*', dict['hi' => 'hello'], '*');
        $loader->addMessages('es', '*', dict['hi' => 'hola'], '*');
        $loader->addMessages('fr', '*', dict['hi' => 'bonjour'], '*');
        $app->instance<Translator>(new Translator($loader, 'en'));
        $this->messages = new Ref(vec[]);
        $messages = $this->messages;
        $manager = new ChannelManager($app);
        $manager->extend(
            'mail',
            $_ ==> new SendingNotificationsWithLocaleTestChannel($messages),
        );
        $app->instance<ChannelManager>($manager);
        $app->instance<Dispatcher>($manager);
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication($app);
        $this->app = $app;
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
        Container::setInstance(null);
    }

    public async function testMailIsSentWithDefaultLocale(): Awaitable<void> {
        await NotificationFacade::send(
            new NotifiableLocalizedUser(),
            new GreetingMailNotification(),
        );

        self::assertEquals(vec['hello'], $this->messages->value);
    }

    public async function testMailIsSentWithFacadeSelectedLocale(
    ): Awaitable<void> {
        await NotificationFacade::locale('fr')
            ->send(
                new NotifiableLocalizedUser(),
                new GreetingMailNotification(),
            );

        self::assertEquals(vec['bonjour'], $this->messages->value);
    }

    public async function testMailIsSentWithFacadeSelectedLocaleAfterAnotherNotificationWasSent(
    ): Awaitable<void> {
        $user = new NotifiableLocalizedUser();

        await NotificationFacade::send($user, new GreetingMailNotification());
        await NotificationFacade::locale('fr')
            ->send($user, new GreetingMailNotification());

        self::assertEquals(vec['hello', 'bonjour'], $this->messages->value);
    }

    public async function testFacadeSelectedLocaleIsNotUsedForLaterNotifications(
    ): Awaitable<void> {
        $user = new NotifiableLocalizedUser();

        await NotificationFacade::locale('fr')
            ->send($user, new GreetingMailNotification());
        await NotificationFacade::send($user, new GreetingMailNotification());
        await $user->notify(new GreetingMailNotification());

        self::assertEquals(
            vec['bonjour', 'hello', 'hello'],
            $this->messages->value,
        );
    }

    public async function testMailIsSentWithNotificationSelectedLocale(
    ): Awaitable<void> {
        await NotificationFacade::send(
            vec[new NotifiableLocalizedUser(), new NotifiableLocalizedUser()],
            (new GreetingMailNotification())->locale('fr'),
        );

        self::assertEquals(vec['bonjour', 'bonjour'], $this->messages->value);
        self::assertSame('en', ($this->app as nonnull)->getLocale());
    }

    public async function testLocaleIsSentWithNotifiablePreferredLocale(
    ): Awaitable<void> {
        $recipient = new NotifiableEmailLocalePreferredUser('fr');

        await $recipient->notify(new GreetingMailNotification());

        self::assertEquals(vec['bonjour'], $this->messages->value);
    }

    public async function testLocaleIsSentWithNotifiablePreferredLocaleForMultipleRecipients(
    ): Awaitable<void> {
        await NotificationFacade::send(
            vec[
                new NotifiableEmailLocalePreferredUser('fr'),
                new NotifiableEmailLocalePreferredUser('es'),
                new NotifiableLocalizedUser(),
            ],
            new GreetingMailNotification(),
        );

        self::assertEquals(
            vec['bonjour', 'hola', 'hello'],
            $this->messages->value,
        );
    }

    public async function testLocaleIsSentWithNotificationSelectedLocaleOverridingNotifiablePreferredLocale(
    ): Awaitable<void> {
        $recipient = new NotifiableEmailLocalePreferredUser('es');

        await $recipient->notify(
            (new GreetingMailNotification())->locale('fr'),
        );

        self::assertEquals(vec['bonjour'], $this->messages->value);
    }

    public async function testLocaleIsSentWithFacadeSelectedLocaleOverridingNotifiablePreferredLocale(
    ): Awaitable<void> {
        await NotificationFacade::locale('fr')->send(
            new NotifiableEmailLocalePreferredUser('es'),
            new GreetingMailNotification(),
        );

        self::assertEquals(vec['bonjour'], $this->messages->value);
    }
}

// Records the greeting, translated in the locale the notification is sent
// in.
final class SendingNotificationsWithLocaleTestChannel
    implements NotificationChannel {
    public function __construct(private Ref<vec<string>> $messages) {}

    public async function send(
        NotifiableEntity $_notifiable,
        Notification $_notification,
    ): Awaitable<mixed> {
        $this->messages->value[] = (string)Container::getInstance()
            ->get<Translator>()
            ->get('hi');
        return null;
    }
}

final class NotifiableLocalizedUser implements NotifiableEntity {
    use RoutesNotifications;
}

final class NotifiableEmailLocalePreferredUser
    implements NotifiableEntity, HasLocalePreference {
    use RoutesNotifications;

    public function __construct(private string $emailLocale) {}

    public function preferredLocale(): ?string {
        return $this->emailLocale;
    }
}

final class GreetingMailNotification extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }
}

<<__EntryPoint>>
async function laravel_integration_notifications_sending_notifications_with_locale_test(
): Awaitable<void> {
    await (new SendingNotificationsWithLocaleTest())->run();
}
