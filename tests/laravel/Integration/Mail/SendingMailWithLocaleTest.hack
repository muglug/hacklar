namespace Hacklar\Test\Laravel\Integration\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;
use type Illuminate\Mail\{Mailable, Mailer};
use type Illuminate\Mail\Transport\ArrayTransport;
use type Illuminate\Translation\{ArrayLoader, Translator};

/**
 * Port of laravel/framework
 * tests/Integration/Mail/SendingMailWithLocaleTest.php.
 *
 * The application has an 'en' locale and a translator over an ArrayLoader
 * holding the JSON strings Laravel's test loads with setLoaded(); the mail
 * goes through an array-transport mailer, and the Fixtures/view.blade.php
 * view ({{ __('nom') }}) is a view callback that translates 'nom'.
 *
 * Left out: testMailIsSentWithLocaleUpdatedListenersCalled (Carbon's
 * localized diffForHumans), and the HasLocalePreference cases
 * (testLocaleIsSentWithModelPreferredLocale,
 * testLocaleIsSentWithSelectedLocaleOverridingModelPreferredLocale,
 * testLocaleIsSentWithModelPreferredLocaleWillIgnorePreferredLocaleOfTheCcRecipient,
 * testLocaleIsNotSentWithModelPreferredLocaleWhenThereAreMultipleRecipients):
 * recipients are addresses (MailAddresses), not models with a preferred
 * locale.
 */
final class SendingMailWithLocaleTest extends TestCase {
    private ?Application $app = null;
    private ArrayTransport $transport;

    public function __construct() {
        $this->transport = new ArrayTransport();
    }

    <<__Override>>
    protected function setUp(): void {
        $app = new Application('/tmp');
        $app->setLocale('en');
        $loader = new ArrayLoader();
        $loader->addMessages('en', '*', dict['nom' => 'name'], '*');
        $loader->addMessages('ar', '*', dict['nom' => 'esm'], '*');
        $loader->addMessages('es', '*', dict['nom' => 'nombre'], '*');
        $app->instance<Translator>(new Translator($loader, 'en'));
        $this->app = $app;
        $this->transport = new ArrayTransport();
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testMailIsSentWithDefaultLocale(): Awaitable<void> {
        await $this->mailer()->to('test@mail.com')->send(new TestMail());

        self::assertStringContainsString('name', $this->message(0));
    }

    public async function testMailIsSentWithSelectedLocale(): Awaitable<void> {
        await $this->mailer()
            ->to('test@mail.com')
            ->locale('ar')
            ->send(new TestMail());

        self::assertStringContainsString('esm', $this->message(0));
    }

    public async function testMailIsSentWithLocaleFromMailable(
    ): Awaitable<void> {
        $mailable = new TestMail();
        $mailable->locale('ar');

        await $this->mailer()->to('test@mail.com')->send($mailable);

        self::assertStringContainsString('esm', $this->message(0));
    }

    public async function testLocaleIsSetBackToDefaultAfterMailSent(
    ): Awaitable<void> {
        await $this->mailer()
            ->to('test@mail.com')
            ->locale('ar')
            ->send(new TestMail());
        await $this->mailer()->to('test@mail.com')->send(new TestMail());

        self::assertSame(
            'en',
            Container::getInstance()->get<Translator>()->getLocale(),
        );
        self::assertStringContainsString('esm', $this->message(0));
        self::assertStringContainsString('name', $this->message(1));
    }

    private function mailer(): Mailer {
        return new Mailer('array', $this->transport);
    }

    private function message(int $index): string {
        return $this->transport->messages()->all()[$index]->toString();
    }
}

final class TestMail extends Mailable {
    <<__Override>>
    public async function build(): Awaitable<void> {
        $this->from('hello@laravel.com')
            ->view(
                async $_ ==> (string)Container::getInstance()
                    ->get<Translator>()
                    ->get('nom'),
            );
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_sending_mail_with_locale_test(
): Awaitable<void> {
    await (new SendingMailWithLocaleTest())->run();
}
