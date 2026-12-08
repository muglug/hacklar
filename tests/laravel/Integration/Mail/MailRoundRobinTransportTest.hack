namespace Hacklar\Test\Laravel\Integration\Mail;

use type HackCompat\Mailer\Transport\RoundRobinTransport;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;

/**
 * Port of laravel/framework tests/Integration/Mail/MailRoundRobinTransportTest.php.
 *
 * The manager is built over a container and a typed mail config. The
 * sendmail transport is not ported, so a second array mailer stands in for
 * it.
 *
 * Left out:
 * - testGetRoundRobinTransportWithLaravel6StyleMailConfiguration: the typed
 *   mail config has no Laravel 6 mail.driver and flat mail.mailers list.
 */
final class MailRoundRobinTransportTest extends TestCase {
    public function testGetRoundRobinTransportWithConfiguredTransports(): void {
        $manager = new MailManager(new Container(), shape(
            'default' => 'roundrobin',
            'mailers' => dict[
                'roundrobin' => shape(
                    'transport' => 'roundrobin',
                    'mailers' => vec['array_primary', 'array'],
                ),
                'array_primary' => shape('transport' => 'array'),
                'array' => shape('transport' => 'array'),
            ],
        ));

        $transport = $manager->mailer()->getSymfonyTransport();
        self::assertInstanceOf(RoundRobinTransport::class, $transport);
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_mail_roundrobin_transport_test(
): Awaitable<void> {
    await (new MailRoundRobinTransportTest())->run();
}
