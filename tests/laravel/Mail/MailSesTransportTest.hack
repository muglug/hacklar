namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mailer\Header\MetadataHeader;
use type HackCompat\Mime\{Address, Email};
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;
use type Illuminate\Mail\Transport\SesTransport;

/**
 * Port of laravel/framework tests/Mail/MailSesTransportTest.php.
 *
 * The transport posts SendRawEmail to the SES query API over a signing
 * HTTP client instead of the AWS SDK, so:
 * - testSend and testSendError replace the SDK's MockHandler with a
 *   FakeHttpClient and read the recorded form-encoded request in place
 *   of the SDK command's arguments: list members are numbered
 *   (Destinations.member.1), nested keys are dotted, and RawMessage.Data
 *   is base64, which the SDK would otherwise encode itself. The error is
 *   an SES error response rather than a thrown AwsException.
 * - testGetTransport and testSesLocalConfiguration assert the transport's
 *   regional endpoint, since there is no SDK client to ask for its
 *   region.
 * The manager takes a typed config with services.ses folded into each
 * mailer's config, and no view factory or events binding is needed.
 * Nothing is left out.
 */
final class MailSesTransportTest extends TestCase {
    public function testGetTransport(): void {
        $manager = new MailManager(new Container());

        $transport = $manager->createSymfonyTransport(shape(
            'transport' => 'ses',
            'key' => 'foo',
            'secret' => 'bar',
            'region' => 'us-east-1',
        )) as SesTransport;

        self::assertSame(
            'https://email.us-east-1.amazonaws.com',
            $transport->endpoint(),
        );
        self::assertInstanceOf(\Hacklar\HttpClient::class, $transport->ses());

        self::assertSame('ses', $transport->__toString());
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
                'X-Ses-List-Management-Options',
                'contactListName=TestList;topicName=TestTopic',
            );

        $client = new FakeHttpClient(
            $_ ==> shape(
                'status' => 200,
                'body' =>
                    '<SendRawEmailResponse><SendRawEmailResult><MessageId>ses-message-id</MessageId></SendRawEmailResult></SendRawEmailResponse>',
            ),
        );

        await (new SesTransport($client))->send($message);

        $request = $client->sent()[0];
        self::assertSame('POST', $request['method']);
        self::assertSame(
            'https://email.us-east-1.amazonaws.com/',
            $request['url'],
        );
        $arg = self::parseQuery($request['body'] ?? '');

        self::assertSame('SendRawEmail', ($arg['Action'] ?? null));
        self::assertSame('myself@example.com', ($arg['Source'] ?? null));
        self::assertSame(
            vec['me@example.com', 'you@example.com'],
            vec[
                ($arg['Destinations.member.1'] ?? null),
                ($arg['Destinations.member.2'] ?? null),
            ],
        );
        self::assertSame(
            vec['TestList', 'TestTopic'],
            vec[
                ($arg['ListManagementOptions.ContactListName'] ?? null),
                ($arg['ListManagementOptions.TopicName'] ?? null),
            ],
        );
        self::assertSame(
            vec['FooTag', 'TagValue'],
            vec[
                ($arg['Tags.member.1.Name'] ?? null),
                ($arg['Tags.member.1.Value'] ?? null),
            ],
        );
        self::assertStringContainsString(
            'Reply-To: Taylor Otwell <taylor@example.com>',
            \base64_decode($arg['RawMessage.Data'] ?? '') as string,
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
                'body' =>
                    '<ErrorResponse><Error><Code>MessageRejected</Code><Message>Email address is not verified.</Message></Error></ErrorResponse>',
            ),
        );

        await self::assertThrowsAsync(
            TransportException::class,
            () ==> (new SesTransport($client))->send($message),
        );
    }

    public function testSesLocalConfiguration(): void {
        $manager = new MailManager(new Container(), shape(
            'mailers' => dict[
                'ses' => shape(
                    'transport' => 'ses',
                    'region' => 'eu-west-1',
                    'options' => dict[
                        'ConfigurationSetName' => 'Laravel',
                        'Tags' => vec[
                            dict['Name' => 'Laravel', 'Value' => 'Framework'],
                        ],
                    ],
                ),
            ],
        ));

        $mailer = $manager->mailer('ses');

        $transport = $mailer->getSymfonyTransport() as SesTransport;

        self::assertSame(
            'https://email.eu-west-1.amazonaws.com',
            $transport->endpoint(),
        );

        self::assertSame(
            dict[
                'ConfigurationSetName' => 'Laravel',
                'Tags' => vec[
                    dict['Name' => 'Laravel', 'Value' => 'Framework'],
                ],
            ],
            $transport->getOptions(),
        );
    }

    // The form-encoded request body as a dict.
    private static function parseQuery(string $body): dict<string, string> {
        $query = dict[];
        foreach (Str\split($body, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            $query[\rawurldecode($parts[0])] = \rawurldecode($parts[1] ?? '');
        }
        return $query;
    }
}

<<__EntryPoint>>
async function laravel_mail_ses_transport_test(): Awaitable<void> {
    await (new MailSesTransportTest())->run();
}
