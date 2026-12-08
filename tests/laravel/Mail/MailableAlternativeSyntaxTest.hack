namespace Hacklar\Test\Laravel\Mail;

use type Illuminate\Mail\Mailable;
use type Illuminate\Mail\Mailables\{Address, Content, Envelope};

/**
 * Port of laravel/framework tests/Mail/MailableAlternativeSyntaxTest.php.
 *
 * Every case is ported. Hack differences:
 * - Hack has no named arguments, so Envelope and Content take positional
 *   ones.
 * - The view is a callback rather than a view name; the test renders it
 *   to check it is the content's view.
 * - prepareMailableForDelivery() is protected and async; the stub exposes
 *   it through prepare() instead of the test invoking it by reflection.
 */
final class MailableAlternativeSyntaxTest
    extends \Hacklar\Test\Laravel\TestCase {
    public async function testBasicMailableInspection(): Awaitable<void> {
        $mailable = new MailableAlternativeSyntaxTestMailable();

        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        self::assertTrue($mailable->hasCc('adam@laravel.com'));
        self::assertTrue($mailable->hasBcc('tyler@laravel.com'));
        self::assertTrue(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertFalse($mailable->hasTo('taylor@laravel.com', 'Wrong Name'));

        $mailable->to(new Address('abigail@laravel.com', 'Abigail Otwell'));
        self::assertTrue(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );

        self::assertTrue($mailable->hasSubject('Test Subject'));
        self::assertFalse($mailable->hasSubject('Wrong Subject'));
        self::assertTrue($mailable->hasTag('tag-1'));
        self::assertTrue(
            $mailable->hasMetadata('test-meta', 'test-meta-value'),
        );

        await $mailable->prepare();

        $view = $mailable->view;
        self::assertNotNull($view);
        self::assertSame('test-view', await ($view as nonnull)(dict[]));
        self::assertEquals(
            dict['test-data-key' => 'test-data-value'],
            $mailable->viewData,
        );
        self::assertCount(2, $mailable->to);
        self::assertCount(1, $mailable->cc);
        self::assertCount(1, $mailable->bcc);
    }

    public function testEnvelopesCanReceiveAdditionalRecipients(): void {
        $envelope = new Envelope(null, vec['taylor@example.com']);
        $envelope->to(new Address('taylorotwell@example.com'));

        self::assertCount(2, $envelope->to);
        self::assertSame('taylor@example.com', $envelope->to[0]->address);
        self::assertSame('taylorotwell@example.com', $envelope->to[1]->address);

        $envelope->to('abigailotwell@example.com', 'Abigail Otwell');
        self::assertSame(
            'abigailotwell@example.com',
            $envelope->to[2]->address,
        );
        self::assertSame('Abigail Otwell', $envelope->to[2]->name);

        $envelope->to('adam@example.com');
        self::assertSame('adam@example.com', $envelope->to[3]->address);
        self::assertNull($envelope->to[3]->name);

        $envelope->to(vec['jeffrey@example.com', 'tyler@example.com']);
        self::assertSame('jeffrey@example.com', $envelope->to[4]->address);
        self::assertSame('tyler@example.com', $envelope->to[5]->address);

        $envelope->from('dries@example.com', 'Dries Vints');
        self::assertSame('dries@example.com', $envelope->from?->address);
        self::assertSame('Dries Vints', $envelope->from?->name);
    }
}

final class MailableAlternativeSyntaxTestMailable extends Mailable {
    <<__Override>>
    public function envelope(): Envelope {
        return new Envelope(
            null,
            vec[new Address('taylor@laravel.com', 'Taylor Otwell')],
            vec[new Address('adam@laravel.com', 'Adam Wathan')],
            vec[new Address('tyler@laravel.com', 'Tyler Blair')],
            vec[],
            'Test Subject',
            vec['tag-1', 'tag-2'],
            dict['test-meta' => 'test-meta-value'],
        );
    }

    <<__Override>>
    public function content(): Content {
        return new Content(
            async $_ ==> 'test-view',
            null,
            null,
            dict['test-data-key' => 'test-data-value'],
        );
    }

    public function prepare(): Awaitable<void> {
        return $this->prepareMailableForDelivery();
    }
}

<<__EntryPoint>>
async function laravel_mailable_alternative_syntax_test(): Awaitable<void> {
    await (new MailableAlternativeSyntaxTest())->run();
}
