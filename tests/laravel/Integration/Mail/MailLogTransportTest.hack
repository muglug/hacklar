namespace Hacklar\Test\Laravel\Integration\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Mime\Email;
use type HH\Lib\Ref;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Log\{Logger, LogManager};
use type Illuminate\Mail\{Attachment, MailManager, Message};
use type Illuminate\Mail\Transport\LogTransport;

/**
 * Port of laravel/framework tests/Integration/Mail/MailLogTransportTest.php.
 *
 * The mailer comes from a MailManager over a container with the config and
 * a LogManager bound; mail.driver is the log mailer's transport. The
 * configured-channel case checks that the transport logs to the "mail"
 * channel the LogManager builds, where Laravel inspects that channel's
 * Monolog handlers (Monolog is not ported). The logger double is a Logger
 * whose MessageLogged listener keeps the logged message. Nothing is left
 * out.
 */
final class MailLogTransportTest extends TestCase {
    private string $storage = '';

    <<__Override>>
    protected function setUp(): void {
        $this->storage =
            \sys_get_temp_dir().'/laravel-mail-log-'.\bin2hex(\random_bytes(6));
    }

    <<__Override>>
    protected function tearDown(): void {
        $file = $this->storage.'/mail.log';
        if (\is_file($file)) \unlink($file);
        if (\is_dir($this->storage)) \rmdir($this->storage);
    }

    public function testGetLogTransportWithConfiguredChannel(): void {
        $app = new Container();
        $app->instance<Config>(new Config(dict[
            'logging' => dict[
                'default' => 'stack',
                'channels' => dict[
                    'mail' => dict[
                        'driver' => 'single',
                        'path' => $this->storage.'/mail.log',
                    ],
                ],
            ],
        ]));
        $logs = new LogManager($app);
        $app->instance<LogManager>($logs);
        $manager = new MailManager(
            $app,
            shape(
                'default' => 'log',
                'log_channel' => 'mail',
                'mailers' => dict['log' => shape('transport' => 'log')],
            ),
        );

        $transport = $manager->mailer()->getSymfonyTransport();
        self::assertInstanceOf(LogTransport::class, $transport);

        $logger = ($transport as LogTransport)->logger();
        self::assertSame($logs->channel('mail'), $logger);
        self::assertCount(1, $logger->getLogger());
    }

    public async function testItDecodesTheMessageBeforeLogging(
    ): Awaitable<void> {
        $message = (new Message(new Email()))
            ->from('noreply@example.com', 'no-reply')
            ->to('taylor@example.com', 'Taylor')
            ->html(self::BODY)
            ->text('A text part');

        $actualLoggedValue = await self::getLoggedEmailMessage($message);

        self::assertStringNotContainsString("=\r\n", $actualLoggedValue);
        self::assertStringContainsString('href=', $actualLoggedValue);
        self::assertStringContainsString('Burt & Irving', $actualLoggedValue);
        self::assertStringContainsString(
            'https://example.com/reset-password=5e113c71a4c210aff04b3fa66f1b1299',
            $actualLoggedValue,
        );
    }

    public async function testItOnlyDecodesQuotedPrintablePartsOfTheMessageBeforeLogging(
    ): Awaitable<void> {
        $message = (new Message(new Email()))
            ->from('noreply@example.com', 'no-reply')
            ->to('taylor@example.com', 'Taylor')
            ->html(self::BODY)
            ->text('A text part')
            ->attach(
                Attachment::fromData(() ==> 'My attachment', 'attachment.txt'),
            );

        $actualLoggedValue = await self::getLoggedEmailMessage($message);

        self::assertStringContainsString('href=', $actualLoggedValue);
        self::assertStringContainsString('Burt & Irving', $actualLoggedValue);
        self::assertStringContainsString(
            'https://example.com/reset-password=5e113c71a4c210aff04b3fa66f1b1299',
            $actualLoggedValue,
        );
        self::assertStringContainsString(
            'name=attachment.txt',
            $actualLoggedValue,
        );
        self::assertStringContainsString(
            'filename=attachment.txt',
            $actualLoggedValue,
        );
    }

    public function testGetLogTransportWithPsrLogger(): void {
        $app = new Container();
        $logger = $app->instance<Logger>(
            new Logger(\Hacklar\LogLevel::DEBUG, $_ ==> {}),
        );
        $manager = new MailManager(
            $app,
            shape(
                'default' => 'log',
                'mailers' => dict['log' => shape('transport' => 'log')],
            ),
        );

        $transportLogger =
            ($manager->mailer()->getSymfonyTransport() as LogTransport)
                ->logger();

        self::assertSame($logger, $transportLogger);
    }

    const string BODY = 'Hi,

<a href="https://example.com/reset-password=5e113c71a4c210aff04b3fa66f1b1299">Click here to reset your password</a>.

All the best,

Burt & Irving';

    private static async function getLoggedEmailMessage(
        Message $message,
    ): Awaitable<string> {
        $loggedValue = new Ref('');
        $logger = new Logger(\Hacklar\LogLevel::DEBUG, $_ ==> {});
        $logger->listen($event ==> {
            $loggedValue->value = $event->message;
        });

        await (new LogTransport($logger))->send($message->getSymfonyMessage());

        return $loggedValue->value;
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_mail_log_transport_test(
): Awaitable<void> {
    await (new MailLogTransportTest())->run();
}
