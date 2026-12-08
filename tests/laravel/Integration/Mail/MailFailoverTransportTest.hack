namespace Hacklar\Test\Laravel\Integration\Mail;

use type HackCompat\Mailer\Transport\{FailoverTransport, RoundRobinTransport};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;

/**
 * Port of laravel/framework tests/Integration/Mail/MailFailoverTransportTest.php.
 *
 * The manager is built over a container and a typed mail config. The
 * sendmail transport is not ported, so a second array mailer stands in for
 * it.
 *
 * Left out:
 * - testGetFailoverTransportWithLaravel6StyleMailConfiguration: the typed
 *   mail config has no Laravel 6 mail.driver and flat mail.mailers list.
 */
final class MailFailoverTransportTest extends TestCase {
    public function testGetFailoverTransportWithConfiguredTransports(): void {
        $manager = new MailManager(new Container(), shape(
            'default' => 'failover',
            'mailers' => dict[
                'failover' => shape(
                    'transport' => 'failover',
                    'mailers' => vec['array_primary', 'array'],
                ),
                'array_primary' => shape('transport' => 'array'),
                'array' => shape('transport' => 'array'),
            ],
        ));

        $transport = $manager->mailer()->getSymfonyTransport();
        self::assertInstanceOf(FailoverTransport::class, $transport);
    }

    public function testGetFailoverTransportWithConfiguredRetryPeriod(): void {
        $manager = new MailManager(new Container(), shape(
            'default' => 'failover',
            'mailers' => dict[
                'failover' => shape(
                    'transport' => 'failover',
                    'mailers' => vec['array_primary', 'array'],
                    'retry_after' => 5,
                ),
                'array_primary' => shape('transport' => 'array'),
                'array' => shape('transport' => 'array'),
            ],
        ));

        $transport = $manager->mailer()->getSymfonyTransport();
        $property =
            new \ReflectionProperty(RoundRobinTransport::class, 'retryPeriod');
        $property->setAccessible(true);
        self::assertSame(5, $property->getValue($transport));
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_mail_failover_transport_test(
): Awaitable<void> {
    await (new MailFailoverTransportTest())->run();
}
