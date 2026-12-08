namespace Hacklar\Test\Laravel\Integration\Mail;

use type HackCompat\Mailer\Transport\{FailoverTransport, RoundRobinTransport};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Mail\{MailConfig, MailManager};
use type Illuminate\Mail\Transport\ArrayTransport;

/**
 * Port of laravel/framework tests/Integration/Mail/MailManagerTest.php.
 *
 * The manager is built over a container and a typed mail config, without
 * Testbench. Mailer names are strings, so the backed enum is declared
 * `as string` to pass for its value; setDefaultDriver() changes the manager's default, as there
 * is no config repository. The failover and roundrobin cases are Hack
 * additions for createRoundrobinTransportOfClass(), which builds the
 * transport with a typed factory where Laravel takes the class name.
 * Left out: testMailUrlConfig, testMailUrlConfigWithAutoTls,
 * testMailUrlConfigWithAutoTlsDisabled and testBuild (the smtp transport
 * is not ported).
 */
final class MailManagerTest extends TestCase {
    public function testEmptyTransportConfig(): void {
        foreach (vec['', ' '] as $transport) {
            $manager = self::manager(shape(
                'mailers' => dict[
                    'custom_smtp' => shape('transport' => $transport),
                ],
            ));
            self::assertThrows(
                \InvalidArgumentException::class,
                () ==> $manager->mailer('custom_smtp'),
                'Unsupported mail transport ['.$transport.'].',
            );
        }

        $manager = self::manager(shape(
            'mailers' => dict['custom_smtp' => shape()],
        ));
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $manager->mailer('custom_smtp'),
            'Unsupported mail transport [].',
        );
    }

    public function testMailManagerCanResolveBackedEnumMailer(): void {
        $manager = self::manager(self::arrayConfig());

        $mailer1 = $manager->mailer(MailerName::ArrayMailer);
        $mailer2 = $manager->mailer('array');

        self::assertSame($mailer1, $mailer2);
        self::assertInstanceOf(
            ArrayTransport::class,
            $mailer1->getSymfonyTransport(),
        );
    }

    public function testMailManagerCanResolveBackedEnumDriver(): void {
        $manager = self::manager(self::arrayConfig());

        $mailer1 = $manager->driver(MailerName::ArrayMailer);
        $mailer2 = $manager->driver('array');

        self::assertSame($mailer1, $mailer2);
    }

    public function testSetDefaultDriverAcceptsBackedEnum(): void {
        $manager = self::manager(self::arrayConfig());

        $manager->setDefaultDriver(MailerName::ArrayMailer);

        self::assertSame('array', $manager->getDefaultDriver());
    }

    public function testPurgeAcceptsBackedEnum(): void {
        $manager = self::manager(self::arrayConfig());

        $mailer1 = $manager->mailer(MailerName::ArrayMailer);
        $manager->purge(MailerName::ArrayMailer);
        $mailer2 = $manager->mailer(MailerName::ArrayMailer);

        self::assertNotSame($mailer1, $mailer2);
    }

    public async function testGlobalToAddressWithoutName(): Awaitable<void> {
        $config = self::arrayConfig();
        $config['to'] = shape('address' => 'taylor@laravel.com');
        // Testbench's default mail.from.
        $config['from'] = shape(
            'address' => 'hello@example.com',
            'name' => 'Example',
        );
        $mailer = self::manager($config)->mailer('array');

        $sentMessage = await $mailer->raw('Hello World', $message ==> {
            $message->to('jack@laravel.com');
        });

        self::assertStringContainsString(
            'To: taylor@laravel.com',
            ($sentMessage as nonnull)->toString(),
        );
    }

    public function testFailoverAndRoundrobinTransportsWrapTheirMailers(
    ): void {
        $manager = self::manager(shape(
            'mailers' => dict[
                'array' => shape('transport' => 'array'),
                'failover' => shape(
                    'transport' => 'failover',
                    'mailers' => vec['array'],
                ),
                'roundrobin' => shape(
                    'transport' => 'roundrobin',
                    'mailers' => vec['array'],
                ),
                'missing' => shape(
                    'transport' => 'failover',
                    'mailers' => vec['nope'],
                ),
            ],
        ));

        self::assertInstanceOf(
            FailoverTransport::class,
            $manager->mailer('failover')->getSymfonyTransport(),
        );
        self::assertInstanceOf(
            RoundRobinTransport::class,
            $manager->mailer('roundrobin')->getSymfonyTransport(),
        );
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $manager->mailer('missing'),
            'Mailer [nope] is not defined.',
        );
    }

    private static function arrayConfig(): MailConfig {
        return
            shape('mailers' => dict['array' => shape('transport' => 'array')]);
    }

    private static function manager(MailConfig $config): MailManager {
        return new MailManager(new Container(), $config);
    }
}

// Laravel's MailerName backed enum; mailer names are strings, so it is
// usable as its value.
enum MailerName: string as string {
    ArrayMailer = 'array';
}

<<__EntryPoint>>
async function laravel_integration_mail_mail_manager_test(): Awaitable<void> {
    await (new MailManagerTest())->run();
}
