namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mime\{Address, Email};
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;
use type Illuminate\Mail\Transport\CloudflareTransport;

/**
 * Port of laravel/framework tests/Mail/MailCloudflareTransportTest.php.
 *
 * Symfony's MockHttpClient becomes a FakeHttpClient; the tests read the
 * recorded request instead of capturing it by reference. Request headers
 * are a plain name => value dict rather than Symfony's normalized
 * headers, so the authorization assertion checks the Authorization value.
 * The manager takes a typed config with services.cloudflare folded into
 * the transport config. Nothing is left out.
 */
final class MailCloudflareTransportTest extends TestCase {
    public function testGetTransport(): void {
        $manager = new MailManager(new Container());

        $transport = $manager->createSymfonyTransport(shape(
            'transport' => 'cloudflare',
            'account_id' => 'test-account-id',
            'token' => 'test-token',
        ));

        self::assertInstanceOf(CloudflareTransport::class, $transport);
        self::assertSame('cloudflare', $transport->__toString());
    }

    public async function testSend(): Awaitable<void> {
        $client = self::client();

        $transport =
            new CloudflareTransport('test-account-id', 'test-key', $client);

        $message = new Email();
        $message->subject('Test subject');
        $message->html('<p>Hello</p>');
        $message->text('Hello');
        $message->sender('sender@example.com');
        $message->to('me@example.com');
        $message->cc('cc@example.com');
        $message->bcc('bcc@example.com');
        $message->replyTo('taylor@example.com');
        $message->getHeaders()->addTextHeader('X-Custom-Header', 'CustomValue');

        await $transport->send($message);

        $request = $client->sent()[0];
        $requestUrl = $request['url'];
        $requestBody = self::body($client);
        $requestHeaders = $request['headers'];

        self::assertStringContainsString('test-account-id', $requestUrl);
        self::assertSame(
            'https://api.cloudflare.com/client/v4/accounts/test-account-id/email/sending/send',
            $requestUrl,
        );
        self::assertSame('sender@example.com', ($requestBody['from'] ?? null));
        self::assertSame(vec['me@example.com'], ($requestBody['to'] ?? null));
        self::assertSame(vec['cc@example.com'], ($requestBody['cc'] ?? null));
        self::assertSame(vec['bcc@example.com'], ($requestBody['bcc'] ?? null));
        self::assertSame('taylor@example.com', (
            $requestBody['reply_to'] ?? null
        ));
        self::assertSame('Test subject', ($requestBody['subject'] ?? null));
        self::assertSame('<p>Hello</p>', ($requestBody['html'] ?? null));
        self::assertSame('Hello', ($requestBody['text'] ?? null));
        self::assertSame(
            'CustomValue',
            (
                ($requestBody['headers'] ?? null) as dict<_, _>
            )['X-Custom-Header'] ??
                null,
        );
        self::assertArrayHasKey('Authorization', $requestHeaders);
        self::assertSame('Bearer test-key', (
            $requestHeaders['Authorization'] ?? null
        ));
    }

    public async function testSendWithNamedAddresses(): Awaitable<void> {
        $client = self::client();

        $transport =
            new CloudflareTransport('test-account-id', 'test-key', $client);

        $message = new Email();
        $message->subject('Test subject');
        $message->text('Hello');
        $message->sender(new Address('sender@example.com', 'Taylor Otwell'));
        $message->to('me@example.com');
        $message->replyTo(new Address('taylor@example.com', 'Taylor Otwell'));

        await $transport->send($message);

        $requestBody = self::body($client);
        self::assertSame(
            dict[
                'name' => 'Taylor Otwell',
                'address' => 'sender@example.com',
            ],
            ($requestBody['from'] ?? null),
        );
        self::assertSame(
            dict[
                'name' => 'Taylor Otwell',
                'address' => 'taylor@example.com',
            ],
            ($requestBody['reply_to'] ?? null),
        );
    }

    public async function testSendWithAttachment(): Awaitable<void> {
        $client = self::client();

        $transport =
            new CloudflareTransport('test-account-id', 'test-key', $client);

        $message = new Email();
        $message->subject('With attachment');
        $message->text('See attached');
        $message->sender('sender@example.com');
        $message->to('me@example.com');
        $message->attach('file contents', 'document.txt', 'text/plain');

        await $transport->send($message);

        $attachments = (self::body($client)['attachments'] ?? null) as vec<_>;
        self::assertCount(1, $attachments);
        $attachment = $attachments[0] as dict<_, _>;
        self::assertSame('document.txt', ($attachment['filename'] ?? null));
        self::assertSame('text/plain', ($attachment['type'] ?? null));
        self::assertSame('attachment', ($attachment['disposition'] ?? null));
        self::assertNotEmpty($attachment['content'] ?? null);
    }

    public async function testSendWithInlineAttachment(): Awaitable<void> {
        $client = self::client();

        $transport =
            new CloudflareTransport('test-account-id', 'test-key', $client);

        $message = new Email();
        $message->subject('With inline attachment');
        $message->text('See image');
        $message->sender('sender@example.com');
        $message->to('me@example.com');
        $message->embed('file contents', 'image.png', 'image/png');

        await $transport->send($message);

        $attachments = (self::body($client)['attachments'] ?? null) as vec<_>;
        self::assertCount(1, $attachments);
        $attachment = $attachments[0] as dict<_, _>;
        self::assertSame('image.png', ($attachment['filename'] ?? null));
        self::assertSame('image/png', ($attachment['type'] ?? null));
        self::assertSame('inline', ($attachment['disposition'] ?? null));
        self::assertSame('image.png', ($attachment['content_id'] ?? null));
        self::assertNotEmpty($attachment['content'] ?? null);
    }

    public async function testSendThrowsOnApiFailure(): Awaitable<void> {
        $client = new FakeHttpClient(
            $_ ==> shape(
                'status' => 400,
                'body' => \json_encode(dict[
                    'success' => false,
                    'errors' => vec[
                        dict[
                            'code' => 10001,
                            'message' => 'invalid_request_schema',
                        ],
                    ],
                    'messages' => vec[],
                    'result' => null,
                ]) as string,
            ),
        );

        $transport =
            new CloudflareTransport('test-account-id', 'test-key', $client);

        $message = new Email();
        $message->subject('Fail');
        $message->text('Body');
        $message->sender('sender@example.com');
        $message->to('me@example.com');

        try {
            await $transport->send($message);
        } catch (TransportException $e) {
            self::assertSame('invalid_request_schema', $e->getMessage());
            self::assertSame(400, $e->getCode());
            return;
        }
        self::fail('Failed asserting that TransportException is thrown.');
    }

    // A client that answers with Cloudflare's success response.
    private static function client(): FakeHttpClient {
        return new FakeHttpClient(
            $_ ==> shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'success' => true,
                    'errors' => vec[],
                    'messages' => vec[],
                    'result' => dict[
                        'delivered' => vec['me@example.com'],
                        'permanent_bounces' => vec[],
                        'queued' => vec[],
                    ],
                ]) as string,
            ),
        );
    }

    // The JSON body of the last request.
    private static function body(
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
}

<<__EntryPoint>>
async function laravel_mail_cloudflare_transport_test(): Awaitable<void> {
    await (new MailCloudflareTransportTest())->run();
}
