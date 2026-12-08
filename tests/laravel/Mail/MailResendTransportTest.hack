namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Testing\FakeHttpClient;
use type HackCompat\Mime\Email;
use type Illuminate\Container\Container;
use type Illuminate\Mail\MailManager;
use type Illuminate\Mail\Transport\ResendTransport;

/**
 * Port of laravel/framework tests/Mail/MailResendTransportTest.php.
 *
 * The transport posts to the Resend API over an HTTP client instead of
 * calling the resend-php SDK, so testSend replaces the mocked SDK email
 * service with a FakeHttpClient that returns the API's JSON, and also
 * asserts on the recorded request (URL, bearer key and JSON payload). The
 * manager takes a typed config, so services.resend's key is passed in the
 * transport config. Nothing is left out.
 */
final class MailResendTransportTest extends TestCase {
    public function testGetTransport(): void {
        $manager = new MailManager(new Container());

        $transport = $manager->createSymfonyTransport(
            shape('transport' => 'resend', 'key' => 'foo'),
        );

        self::assertSame('resend', $transport->__toString());
    }

    public async function testSend(): Awaitable<void> {
        $email = new Email();
        $email->subject('Foo subject');
        $email->text('Bar body');
        $email->sender('myself@example.com');
        $email->to('me@example.com');

        $client = new FakeHttpClient(
            $_ ==> shape(
                'status' => 200,
                'body' => \json_encode(dict[
                    'id' => 'resend_id_test',
                    'from' => 'myself@example.com',
                    'to' => 'me@example.com',
                    'created_at' => '2023-04-08T00:00:00.000Z',
                ]) as string,
            ),
        );

        $transport = new ResendTransport($client, 'foo');
        $sentMessage = (await $transport->send($email)) as nonnull;

        self::assertSame('resend_id_test', $sentMessage->getMessageId());
        self::assertSame(
            'resend_id_test',
            $sentMessage->getOriginalMessage()
                ->getHeaders()
                ->get('X-Resend-Email-ID')
                ?->getBodyAsString(),
        );

        $request = $client->sent()[0];
        self::assertSame('POST', $request['method']);
        self::assertSame('https://api.resend.com/emails', $request['url']);
        self::assertSame('Bearer foo', (
            $request['headers']['Authorization'] ?? null
        ));
        $body = self::decode($request['body'] ?? '');
        self::assertSame('myself@example.com', ($body['from'] ?? null));
        self::assertSame(vec['me@example.com'], ($body['to'] ?? null));
        self::assertSame('Foo subject', ($body['subject'] ?? null));
        self::assertSame('Bar body', ($body['text'] ?? null));
    }

    private static function decode(string $json): dict<arraykey, mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
}

<<__EntryPoint>>
async function laravel_mail_resend_transport_test(): Awaitable<void> {
    await (new MailResendTransportTest())->run();
}
