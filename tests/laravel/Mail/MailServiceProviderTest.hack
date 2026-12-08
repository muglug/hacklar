namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Mail\{Factory, Mailer as MailerContract};
use type Illuminate\Foundation\Application;
use type Illuminate\Mail\{MailManager, MailServiceProvider, Mailer};

/**
 * Hack-only cases for Illuminate\Mail\MailServiceProvider, which upstream
 * covers only through the application's boot: the provider binds the
 * manager from the "mail" config and the default mailer under the
 * concrete classes and the contracts.
 */
final class MailServiceProviderTest extends TestCase {
    private static function app(): Application {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withServices($services ==> {
                $services->instance<Config>(new Config(dict[
                    'mail' => dict[
                        'default' => 'array',
                        'mailers' => dict[
                            'array' => dict['transport' => 'array'],
                        ],
                        'from' => dict[
                            'address' => 'hello@example.com',
                            'name' => 'Example',
                        ],
                    ],
                ]));
            })
            ->create();
        $app->register(new MailServiceProvider($app));
        return $app;
    }

    public function testProviderBindsTheManagerAndTheDefaultMailer(): void {
        $app = self::app();
        $manager = $app->service<MailManager>();
        self::assertSame($manager, $app->service<Factory>());
        self::assertSame('array', $manager->getDefaultDriver());
        $mailer = $app->service<Mailer>();
        self::assertSame($manager->mailer(), $mailer);
        self::assertSame($mailer, $app->service<MailerContract>());
    }

    public function testProviderIsDeferred(): void {
        $app = self::app();
        $provider = new MailServiceProvider($app);
        self::assertTrue($provider->isDeferred());
        self::assertContains(MailManager::class, $provider->provides());
    }
}

<<__EntryPoint>>
async function laravel_mail_service_provider_test(): Awaitable<void> {
    await (new MailServiceProviderTest())->run();
}
