namespace Hacklar\Test\Laravel\Integration\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;
use type Illuminate\Mail\Mailable;
use type Illuminate\Translation\{ArrayLoader, Translator};

/**
 * Port of laravel/framework
 * tests/Integration/Mail/RenderingMailWithLocaleTest.php.
 *
 * The application has an 'en' locale and a translator over an ArrayLoader
 * holding the JSON strings Laravel's test loads with setLoaded(). The
 * Fixtures/view.blade.php view ({{ __('nom') }}) is a view callback that
 * translates 'nom' with the application's translator.
 */
final class RenderingMailWithLocaleTest extends TestCase {
    private ?Application $app = null;

    <<__Override>>
    protected function setUp(): void {
        $app = new Application('/tmp');
        $app->setLocale('en');
        $loader = new ArrayLoader();
        $loader->addMessages('en', '*', dict['nom' => 'name'], '*');
        $loader->addMessages('es', '*', dict['nom' => 'nombre'], '*');
        $app->instance<Translator>(new Translator($loader, 'en'));
        $this->app = $app;
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public async function testMailableRendersInDefaultLocale(
    ): Awaitable<void> {
        $mail = new RenderedTestMail();

        self::assertStringContainsString('name', await $mail->render());
    }

    public async function testMailableRendersInSelectedLocale(
    ): Awaitable<void> {
        $mail = (new RenderedTestMail())->locale('es');

        self::assertStringContainsString('nombre', await $mail->render());
        self::assertSame('en', ($this->app as nonnull)->getLocale());
    }

    public async function testMailableRendersInAppSelectedLocale(
    ): Awaitable<void> {
        ($this->app as nonnull)->setLocale('es');
        $mail = new RenderedTestMail();

        self::assertStringContainsString('nombre', await $mail->render());
    }
}

final class RenderedTestMail extends Mailable {
    <<__Override>>
    public async function build(): Awaitable<void> {
        $this->view(
            async $_ ==> (string)Container::getInstance()
                ->get<Translator>()
                ->get('nom'),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_rendering_mail_with_locale_test(
): Awaitable<void> {
    await (new RenderingMailWithLocaleTest())->run();
}
