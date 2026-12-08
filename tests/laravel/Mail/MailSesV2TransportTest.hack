namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Header\MetadataHeader;
use type HackCompat\Mime\{Address, Email};
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;
use type Illuminate\Mail\Transport\SesV2Transport;

/**
 * Port of laravel/framework tests/Mail/MailSesV2TransportTest.php.
 *
 * The transport posts SendEmail as JSON to the SES v2 API over a signing
 * HTTP client instead of the AWS SDK, so:
 * - the send tests replace the SDK's MockHandler with a FakeHttpClient
 *   and read the recorded JSON body in place of the SDK command's
 *   arguments; the command-name assertion becomes one on the request's
 *   method and URL. The sender is FromEmailAddress, the API's field for
 *   what Laravel passes as Source, and Content.Raw.Data is base64, which
 *   the SDK would otherwise encode itself. The error is an SES error
 *   response rather than a thrown AwsException.
 * - testGetTransport and testSesV2LocalConfiguration assert the
 *   transport's regional endpoint, since there is no SDK client to ask
 *   for its region.
 * The manager takes a typed config with services.ses folded into each
 * mailer's config, and no view factory or events binding is needed.
 * Nothing is left out.
 */
final class MailSesV2TransportTest extends TestCase {
    public function testGetTransport(): void {
        $manager = new MailManager(new Container());

        $transport = $manager->createSymfonyTransport(shape(
            'transport' => 'ses-v2',
            'key' => 'foo',
            'secret' => 'bar',
            'region' => 'us-east-1',
        )) as SesV2Transport;

        self::assertSame(
            'https://email.us-east-1.amazonaws.com',
            $transport->endpoint(),
        );
        self::assertInstanceOf(\Hacklar\HttpClient::class, $transport->ses());

        self::assertSame('ses-v2', $transport->__toString());
    }

    public async function testSend(): Awaitable<void> {
        $message = new Email();
        $message->subject('Foo subject');
        $message->text('Bar body');
        $message->sender('myself@example.com');
        $message->to('me@example.com');
        $message->bcc('you@example.com');
        $message->replyTo(new Address('taylor@example.com', 'Taylor Otwell'));
        $message->getHeaders()->add(new MetadataHeader('FooTag', 'TagValue'));
        $message->getHeaders()
            ->addTextHeader(
                'X-SES-LIST-MANAGEMENT-OPTIONS',
                'contactListName=TestList;topicName=TestTopic',
            );

        $client = self::sesClient();

        await (new SesV2Transport($client))->send($message);

        $request = $client->sent()[0];
        self::assertSame('POST', $request['method']);
        self::assertSame(
            'https://email.us-east-1.amazonaws.com/v2/email/outbound-emails',
            $request['url'],
        );

        $arg = self::lastArguments($client);

        self::assertSame('myself@example.com', (
            $arg['FromEmailAddress'] ?? null
        ));
        self::assertSame(
            vec['me@example.com', 'you@example.com'],
            (($arg['Destination'] ?? null) as dict<_, _>)['ToAddresses'] ??
                null,
        );
        self::assertSame(
            dict['ContactListName' => 'TestList', 'TopicName' => 'TestTopic'],
            ($arg['ListManagementOptions'] ?? null),
        );
        self::assertSame(
            vec[dict['Name' => 'FooTag', 'Value' => 'TagValue']],
            ($arg['EmailTags'] ?? null),
        );
        $content = ($arg['Content'] ?? null) as dict<_, _>;
        $raw = (($content['Raw'] ?? null) as dict<_, _>)['Data'] ?? null;
        $raw = $raw as string;
        self::assertStringContainsString(
            'Reply-To: Taylor Otwell <taylor@example.com>',
            \base64_decode($raw) as string,
        );
    }

    public async function testSendWithTenantName(): Awaitable<void> {
        $message = new Email();
        $message->subject('Foo subject');
        $message->text('Bar body');
        $message->sender('myself@example.com');
        $message->to('me@example.com');
        $message->getHeaders()->addTextHeader('X-SES-TENANT-NAME', 'my-tenant');

        $client = self::sesClient();

        await (new SesV2Transport($client))->send($message);

        self::assertSame(
            'my-tenant',
            (self::lastArguments($client)['TenantName'] ?? null),
        );
    }

    public async function testSendWithoutTenantNameDoesNotSetTheOption(
    ): Awaitable<void> {
        $message = new Email();
        $message->subject('Foo subject');
        $message->text('Bar body');
        $message->sender('myself@example.com');
        $message->to('me@example.com');

        $client = self::sesClient();

        await (new SesV2Transport($client))->send($message);

        self::assertFalse(
            C\contains_key(self::lastArguments($client), 'TenantName'),
        );
    }

    public async function testSendError(): Awaitable<void> {
        $message = new Email();
        $message->subject('Foo subject');
        $message->text('Bar body');
        $message->sender('myself@example.com');
        $message->to('me@example.com');

        $client = new FakeHttpClient(
            $_ ==> shape(
                'status' => 400,
                'body' => \json_encode(
                    dict['message' => 'Email address is not verified.'],
                ) as string,
            ),
        );

        await self::assertThrowsAsync(
            TransportException::class,
            () ==> (new SesV2Transport($client))->send($message),
        );
    }

    // Stands in for upstream's SDK client with a mock handler.
    protected static function sesClient(): FakeHttpClient {
        return new FakeHttpClient(
            $_ ==> shape(
                'status' => 200,
                'body' => \json_encode(dict['MessageId' => 'ses-message-id'])
                    as string,
            ),
        );
    }

    // The JSON arguments of the last request, as the SDK command's.
    private static function lastArguments(
        FakeHttpClient $client,
    ): dict<arraykey, mixed> {
        $request = C\last($client->sent()) as nonnull;
        return \json_decode(
            $request['body'] ?? '',
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>;
    }

    public function testSesV2LocalConfiguration(): void {
        $manager = new MailManager(new Container(), shape(
            'mailers' => dict[
                'ses' => shape(
                    'transport' => 'ses-v2',
                    'region' => 'eu-west-1',
                    'options' => dict[
                        'ConfigurationSetName' => 'Laravel',
                        'EmailTags' => vec[
                            dict['Name' => 'Laravel', 'Value' => 'Framework'],
                        ],
                    ],
                ),
            ],
        ));

        $mailer = $manager->mailer('ses');

        $transport = $mailer->getSymfonyTransport() as SesV2Transport;

        self::assertSame(
            'https://email.eu-west-1.amazonaws.com',
            $transport->endpoint(),
        );

        self::assertSame(
            dict[
                'ConfigurationSetName' => 'Laravel',
                'EmailTags' => vec[
                    dict['Name' => 'Laravel', 'Value' => 'Framework'],
                ],
            ],
            $transport->getOptions(),
        );
    }
}

<<__EntryPoint>>
async function laravel_mail_ses_v2_transport_test(): Awaitable<void> {
    await (new MailSesV2TransportTest())->run();
}
