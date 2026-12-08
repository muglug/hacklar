namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\Dict;
use type HackCompat\Mime\Header\UnstructuredHeader;
use type Illuminate\Contracts\Mail\Attachable;
use type Illuminate\Mail\{Attachment, Mailable, Mailer};
use type Illuminate\Mail\Mailables\{Address, Envelope, Headers};
use type Illuminate\Mail\Transport\ArrayTransport;

/**
 * Port of laravel/framework tests/Mail/MailMailableTest.php.
 *
 * Left out:
 * - testMailableIsReleasedWithoutGarbageCollectionAfterSettingPriority and
 *   testMailableIsReleasedWithoutGarbageCollectionAfterSendingWithHeaders:
 *   they check PHP's cycle collector with gc_disable() and WeakReference,
 *   which HHVM does not have.
 *
 * Hack differences:
 * - Laravel's recipients may be any object with email and name properties
 *   (MailableTestUserStub) or a collection of them; here they are
 *   Mailables\Address objects in a vec. Of the empty addresses ('', null,
 *   [], false) only '' and vec[] are recipient types.
 * - The assert* helpers are async, and fail with an InvariantException
 *   whose message has no PHPUnit "Failed asserting that false is true."
 *   suffix.
 * - The anonymous mailables and attachables are named classes. The
 *   attachables wrap their attachment in MailMailableTestAttachable.
 * - Rendering does not need a stubbed view factory, so stubMailer() is
 *   gone; the mailers take only a name and a transport.
 * - build() is protected and async; WelcomeMailableStub makes it public
 *   for testMailableBuildsViewData. Its withLastName() magic call is
 *   with('lastName', ...), and its public $framework property reaches the
 *   view data through buildViewData(), so the data is compared without
 *   key order. Its protected $version property is dropped: upstream only
 *   has it to show protected properties stay out of the view data, and
 *   no properties reach it here.
 * - tap() callbacks are synchronous, so the final assertions of
 *   testMailablesCanBeTapped are awaited after the taps.
 */
final class MailMailableTest extends \Hacklar\Test\Laravel\TestCase {
    private static function taylor(): Address {
        return new Address('taylor@laravel.com', 'Taylor Otwell');
    }

    private static function laravel(): Address {
        return new Address('contact@laravel.com', 'Laravel Framework');
    }

    public async function testMailableSetsRecipientsCorrectly(
    ): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('taylor@laravel.com');
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->to,
        );
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com');
        $mailable->to('taylor@laravel.com', 'Taylor Otwell');

        // Add the same recipient again, but with a different name. This
        // should set the name correctly.
        self::assertTrue(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertHasTo('taylor@laravel.com', 'Taylor Otwell');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('taylor@laravel.com', 'Taylor Otwell');
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->to,
        );
        self::assertTrue(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(vec['taylor@laravel.com']);
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->to,
        );
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        self::assertFalse(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertHasTo('taylor@laravel.com');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==>
                $mailable->assertHasTo('taylor@laravel.com', 'Taylor Otwell'),
            "Did not see expected recipient in email 'to' recipients.\nExpected: [taylor@laravel.com (Taylor Otwell)]\nActual: [taylor@laravel.com]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(vec[shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        )]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->to,
        );
        self::assertTrue(
            $mailable->hasTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(self::taylor());
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->to,
        );
        self::assertTrue($mailable->hasTo(self::taylor()));
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(vec[self::taylor()]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->to,
        );
        self::assertTrue($mailable->hasTo(self::taylor()));
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(vec[self::taylor(), self::taylor(), self::laravel()]);
        self::assertEquals(
            vec[
                shape(
                    'name' => 'Taylor Otwell',
                    'address' => 'taylor@laravel.com',
                ),
                shape(
                    'name' => 'Laravel Framework',
                    'address' => 'contact@laravel.com',
                ),
            ],
            $mailable->to,
        );
        self::assertTrue($mailable->hasTo(self::taylor()));
        self::assertTrue($mailable->hasTo('taylor@laravel.com'));
        await $mailable->assertHasTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('');
        self::assertFalse($mailable->hasTo(self::taylor()));
        self::assertFalse($mailable->hasTo(''));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasTo(''),
            "Did not see expected recipient in email 'to' recipients.\nExpected: []\nActual: [none]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to(vec[]);
        self::assertFalse($mailable->hasTo(self::taylor()));
        self::assertFalse($mailable->hasTo(vec[]));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasTo(vec[]),
            "Did not see expected recipient in email 'to' recipients.\nExpected: [[]]\nActual: [none]",
        );
    }

    public async function testMailableSetsCcRecipientsCorrectly(
    ): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc('taylor@laravel.com');
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc('taylor@laravel.com', 'Taylor Otwell');
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->cc,
        );
        self::assertTrue(
            $mailable->hasCc('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec['taylor@laravel.com']);
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        self::assertFalse(
            $mailable->hasCc('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertHasCc('taylor@laravel.com');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==>
                $mailable->assertHasCc('taylor@laravel.com', 'Taylor Otwell'),
            "Did not see expected recipient in email 'cc' recipients.\nExpected: [taylor@laravel.com (Taylor Otwell)]\nActual: [taylor@laravel.com]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec[shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        )]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->cc,
        );
        self::assertTrue(
            $mailable->hasCc('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(self::taylor());
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc(self::taylor()));
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec[self::taylor()]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc(self::taylor()));
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec[self::taylor(), self::taylor(), self::laravel()]);
        self::assertEquals(
            vec[
                shape(
                    'name' => 'Taylor Otwell',
                    'address' => 'taylor@laravel.com',
                ),
                shape(
                    'name' => 'Laravel Framework',
                    'address' => 'contact@laravel.com',
                ),
            ],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc(self::taylor()));
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec['taylor@laravel.com', 'not-taylor@laravel.com']);
        self::assertEquals(
            vec[
                shape('name' => null, 'address' => 'taylor@laravel.com'),
                shape('name' => null, 'address' => 'not-taylor@laravel.com'),
            ],
            $mailable->cc,
        );
        self::assertTrue($mailable->hasCc('taylor@laravel.com'));
        self::assertTrue($mailable->hasCc('not-taylor@laravel.com'));
        await $mailable->assertHasCc('taylor@laravel.com');
        await $mailable->assertHasCc('not-taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc('');
        self::assertFalse($mailable->hasCc(self::taylor()));
        self::assertFalse($mailable->hasCc(''));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasCc(''),
            "Did not see expected recipient in email 'cc' recipients.\nExpected: []\nActual: [none]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->cc(vec[]);
        self::assertFalse($mailable->hasCc(self::taylor()));
        self::assertFalse($mailable->hasCc(vec[]));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasCc(vec[]),
            "Did not see expected recipient in email 'cc' recipients.\nExpected: [[]]\nActual: [none]",
        );
    }

    public async function testMailableSetsBccRecipientsCorrectly(
    ): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc('taylor@laravel.com');
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc('taylor@laravel.com', 'Taylor Otwell');
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->bcc,
        );
        self::assertTrue(
            $mailable->hasBcc('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec['taylor@laravel.com']);
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        self::assertFalse(
            $mailable->hasBcc('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertHasBcc('taylor@laravel.com');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==>
                $mailable->assertHasBcc('taylor@laravel.com', 'Taylor Otwell'),
            "Did not see expected recipient in email 'bcc' recipients.\nExpected: [taylor@laravel.com (Taylor Otwell)]\nActual: [taylor@laravel.com]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec[shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        )]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->bcc,
        );
        self::assertTrue(
            $mailable->hasBcc('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(self::taylor());
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc(self::taylor()));
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec[self::taylor()]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc(self::taylor()));
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec[self::taylor(), self::taylor(), self::laravel()]);
        self::assertEquals(
            vec[
                shape(
                    'name' => 'Taylor Otwell',
                    'address' => 'taylor@laravel.com',
                ),
                shape(
                    'name' => 'Laravel Framework',
                    'address' => 'contact@laravel.com',
                ),
            ],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc(self::taylor()));
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec['taylor@laravel.com', 'not-taylor@laravel.com']);
        self::assertEquals(
            vec[
                shape('name' => null, 'address' => 'taylor@laravel.com'),
                shape('name' => null, 'address' => 'not-taylor@laravel.com'),
            ],
            $mailable->bcc,
        );
        self::assertTrue($mailable->hasBcc('taylor@laravel.com'));
        self::assertTrue($mailable->hasBcc('not-taylor@laravel.com'));
        await $mailable->assertHasBcc('taylor@laravel.com');
        await $mailable->assertHasBcc('not-taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc('');
        self::assertFalse($mailable->hasBcc(self::taylor()));
        self::assertFalse($mailable->hasBcc(''));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasBcc(''),
            "Did not see expected recipient in email 'bcc' recipients.\nExpected: []\nActual: [none]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->bcc(vec[]);
        self::assertFalse($mailable->hasBcc(self::taylor()));
        self::assertFalse($mailable->hasBcc(vec[]));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasBcc(vec[]),
            "Did not see expected recipient in email 'bcc' recipients.\nExpected: [[]]\nActual: [none]",
        );
    }

    public async function testMailableSetsReplyToCorrectly(): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo('taylor@laravel.com');
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->replyTo,
        );
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo('taylor@laravel.com', 'Taylor Otwell');
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->replyTo,
        );
        self::assertTrue(
            $mailable->hasReplyTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo(
            'taylor@laravel.com',
            'Taylor Otwell',
        );
        await $mailable->assertHasReplyTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(vec['taylor@laravel.com']);
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->replyTo,
        );
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        self::assertFalse(
            $mailable->hasReplyTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertHasReplyTo('taylor@laravel.com');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasReplyTo(
                'taylor@laravel.com',
                'Taylor Otwell',
            ),
            "Did not see expected address as email 'reply to' recipient.\nExpected: [taylor@laravel.com (Taylor Otwell)]\nActual: [taylor@laravel.com]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(vec[shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        )]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->replyTo,
        );
        self::assertTrue(
            $mailable->hasReplyTo('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo('taylor@laravel.com');
        await $mailable->assertHasReplyTo(
            'taylor@laravel.com',
            'Taylor Otwell',
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(self::taylor());
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->replyTo,
        );
        self::assertTrue($mailable->hasReplyTo(self::taylor()));
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(vec[self::taylor()]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->replyTo,
        );
        self::assertTrue($mailable->hasReplyTo(self::taylor()));
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(
            vec[self::taylor(), self::taylor(), self::laravel()],
        );
        self::assertEquals(
            vec[
                shape(
                    'name' => 'Taylor Otwell',
                    'address' => 'taylor@laravel.com',
                ),
                shape(
                    'name' => 'Laravel Framework',
                    'address' => 'contact@laravel.com',
                ),
            ],
            $mailable->replyTo,
        );
        self::assertTrue($mailable->hasReplyTo(self::taylor()));
        self::assertTrue($mailable->hasReplyTo('taylor@laravel.com'));
        await $mailable->assertHasReplyTo('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo('');
        self::assertFalse($mailable->hasReplyTo(self::taylor()));
        self::assertFalse($mailable->hasReplyTo(''));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasReplyTo(''),
            "Did not see expected address as email 'reply to' recipient.\nExpected: []\nActual: [none]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->replyTo(vec[]);
        self::assertFalse($mailable->hasReplyTo(self::taylor()));
        self::assertFalse($mailable->hasReplyTo(vec[]));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasReplyTo(vec[]),
            "Did not see expected address as email 'reply to' recipient.\nExpected: [[]]\nActual: [none]",
        );
    }

    public async function testMailableSetsFromCorrectly(): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from('taylor@laravel.com');
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->from,
        );
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from('taylor@laravel.com', 'Taylor Otwell');
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->from,
        );
        self::assertTrue(
            $mailable->hasFrom('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(vec['taylor@laravel.com']);
        self::assertEquals(
            vec[shape('name' => null, 'address' => 'taylor@laravel.com')],
            $mailable->from,
        );
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        self::assertFalse(
            $mailable->hasFrom('taylor@laravel.com', 'Taylor Otwell'),
        );
        await $mailable->assertFrom('taylor@laravel.com');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertFrom('taylor@laravel.com', 'Taylor Otwell'),
            "Email was not from expected address.\nExpected: [taylor@laravel.com (Taylor Otwell)]\nActual: [taylor@laravel.com]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(vec[shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        )]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->from,
        );
        self::assertTrue(
            $mailable->hasFrom('taylor@laravel.com', 'Taylor Otwell'),
        );
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com', 'Taylor Otwell');
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(self::taylor());
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->from,
        );
        self::assertTrue($mailable->hasFrom(self::taylor()));
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(vec[self::taylor()]);
        self::assertEquals(
            vec[shape(
                'name' => 'Taylor Otwell',
                'address' => 'taylor@laravel.com',
            )],
            $mailable->from,
        );
        self::assertTrue($mailable->hasFrom(self::taylor()));
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(vec[self::taylor(), self::taylor(), self::laravel()]);
        self::assertEquals(
            vec[
                shape(
                    'name' => 'Taylor Otwell',
                    'address' => 'taylor@laravel.com',
                ),
                shape(
                    'name' => 'Laravel Framework',
                    'address' => 'contact@laravel.com',
                ),
            ],
            $mailable->from,
        );
        self::assertTrue($mailable->hasFrom(self::taylor()));
        self::assertTrue($mailable->hasFrom('taylor@laravel.com'));
        await $mailable->assertFrom('taylor@laravel.com');

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from('');
        self::assertFalse($mailable->hasFrom(self::taylor()));
        self::assertFalse($mailable->hasFrom(''));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertFrom(''),
            "Email was not from expected address.\nExpected: []\nActual: [none]",
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->from(vec[]);
        self::assertFalse($mailable->hasFrom(self::taylor()));
        self::assertFalse($mailable->hasFrom(vec[]));
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertFrom(vec[]),
            "Email was not from expected address.\nExpected: [[]]\nActual: [none]",
        );
    }

    public function testMailableSetsSubjectCorrectly(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->subject('foo');
        self::assertTrue($mailable->hasSubject('foo'));
    }

    public function testItIgnoresDuplicatedRawAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->attachData('content1', 'report-1.txt');
        self::assertCount(1, $mailable->rawAttachments);

        $mailable->attachData('content2', 'report-2.txt');
        self::assertCount(2, $mailable->rawAttachments);

        $mailable->attachData('content1', 'report-1.txt');
        $mailable->attachData('content2', 'report-2.txt');
        self::assertCount(2, $mailable->rawAttachments);

        $mailable->attachData('content1', 'report-3.txt');
        $mailable->attachData('content2', 'report-4.txt');
        self::assertCount(4, $mailable->rawAttachments);

        self::assertSame(
            vec[
                shape(
                    'data' => 'content1',
                    'name' => 'report-1.txt',
                    'options' => shape(),
                ),
                shape(
                    'data' => 'content2',
                    'name' => 'report-2.txt',
                    'options' => shape(),
                ),
                shape(
                    'data' => 'content1',
                    'name' => 'report-3.txt',
                    'options' => shape(),
                ),
                shape(
                    'data' => 'content2',
                    'name' => 'report-4.txt',
                    'options' => shape(),
                ),
            ],
            $mailable->rawAttachments,
        );
    }

    public function testItIgnoresDuplicateStorageAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->attachFromStorageDisk('disk1', 'sample/file.txt');
        self::assertCount(1, $mailable->diskAttachments);

        $mailable->attachFromStorageDisk('disk1', 'sample/file2.txt');
        self::assertCount(2, $mailable->diskAttachments);

        $mailable->attachFromStorageDisk(
            'disk1',
            'sample/file.txt',
            'file.txt',
        );
        $mailable->attachFromStorageDisk('disk1', 'sample/file2.txt');
        self::assertCount(2, $mailable->diskAttachments);

        $mailable->attachFromStorageDisk(
            'disk2',
            'sample/file.txt',
            'file.txt',
        );
        $mailable->attachFromStorageDisk('disk2', 'sample/file2.txt');
        self::assertCount(4, $mailable->diskAttachments);

        $mailable->attachFromStorageDisk(
            'disk1',
            'sample/file.txt',
            'custom.txt',
        );
        self::assertCount(5, $mailable->diskAttachments);

        self::assertSame(
            vec[
                shape(
                    'disk' => 'disk1',
                    'path' => 'sample/file.txt',
                    'name' => 'file.txt',
                    'options' => shape(),
                ),
                shape(
                    'disk' => 'disk1',
                    'path' => 'sample/file2.txt',
                    'name' => 'file2.txt',
                    'options' => shape(),
                ),
                shape(
                    'disk' => 'disk2',
                    'path' => 'sample/file.txt',
                    'name' => 'file.txt',
                    'options' => shape(),
                ),
                shape(
                    'disk' => 'disk2',
                    'path' => 'sample/file2.txt',
                    'name' => 'file2.txt',
                    'options' => shape(),
                ),
                shape(
                    'disk' => 'disk1',
                    'path' => 'sample/file.txt',
                    'name' => 'custom.txt',
                    'options' => shape(),
                ),
            ],
            $mailable->diskAttachments,
        );
    }

    public async function testMailableBuildsViewData(): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();

        await $mailable->build();

        $expected = dict[
            'first_name' => 'Taylor',
            'lastName' => 'Otwell',
            'framework' => 'Laravel',
            '__laravel_mailable' => \get_class($mailable),
        ];

        self::assertEquals($expected, $mailable->buildViewData());
    }

    public function testMailerMayBeSet(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->mailer('array');
        self::assertTrue($mailable->usesMailer('array'));

        $mailable->mailer('smtp');
        self::assertTrue($mailable->usesMailer('smtp'));
        self::assertFalse($mailable->usesMailer('ses'));
    }

    public async function testMailablePriorityGetsSent(): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('hello@laravel.com');
        $mailable->from('taylor@laravel.com');
        $mailable->html('test content');

        $mailable->priority(1);

        $sentMessage = await $mailer->send($mailable) as nonnull;

        self::assertSame(
            'hello@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertStringContainsString(
            'X-Priority: 1 (Highest)',
            $sentMessage->toString(),
        );
    }

    public async function testMailableMetadataGetsSent(): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('hello@laravel.com');
        $mailable->from('taylor@laravel.com');
        $mailable->html('test content');

        $mailable->metadata('origin', 'test-suite');
        $mailable->metadata('user_id', 1);

        $sentMessage = await $mailer->send($mailable) as nonnull;

        self::assertSame(
            'hello@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertStringContainsString(
            'X-Metadata-origin: test-suite',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-user_id: 1',
            $sentMessage->toString(),
        );

        self::assertTrue($mailable->hasMetadata('origin', 'test-suite'));
        self::assertTrue($mailable->hasMetadata('user_id', 1));
        self::assertFalse($mailable->hasMetadata('test', 'test'));
        await $mailable->assertHasMetadata('origin', 'test-suite');
        await $mailable->assertHasMetadata('user_id', 1);
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasMetadata('test', 'test'),
            "Email metadata does not match expected value.\nExpected: [test] => [test]\nActual: key [test] not found",
        );
    }

    public async function testMailableMergeMetadata(): Awaitable<void> {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('hello@laravel.com');
        $mailable->from('taylor@laravel.com');
        $mailable->html('test content');

        $mailable->metadata(dict[
            'template_id' => 'external-template-id',
            'customer_id' => 101,
            'order_id' => 1000,
            'subtotal' => 1500,
            'gst' => 150,
            'shipping_fee' => 20,
            'total' => 1670,
        ]);

        self::assertTrue(
            $mailable->hasMetadata('template_id', 'external-template-id'),
        );
        self::assertTrue($mailable->hasMetadata('customer_id', 101));
        self::assertTrue($mailable->hasMetadata('order_id', 1000));
        self::assertTrue($mailable->hasMetadata('subtotal', 1500));
        self::assertTrue($mailable->hasMetadata('gst', 150));
        self::assertTrue($mailable->hasMetadata('shipping_fee', 20));
        self::assertTrue($mailable->hasMetadata('total', 1670));

        $mailer = new Mailer('array', new ArrayTransport());

        $sentMessage = await $mailer->send($mailable) as nonnull;
        self::assertStringContainsString(
            'X-Metadata-template_id: external-template-id',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-customer_id: 101',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-order_id: 1000',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-subtotal: 1500',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-gst: 150',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-shipping_fee: 20',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Metadata-total: 1670',
            $sentMessage->toString(),
        );
    }

    public async function testMailableTagGetsSent(): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->to('hello@laravel.com');
        $mailable->from('taylor@laravel.com');
        $mailable->html('test content');

        $mailable->tag('test');
        $mailable->tag('foo');

        $sentMessage = await $mailer->send($mailable) as nonnull;

        self::assertSame(
            'hello@laravel.com',
            $sentMessage->getEnvelope()->getRecipients()[0]->getAddress(),
        );
        self::assertStringContainsString(
            'X-Tag: test',
            $sentMessage->toString(),
        );
        self::assertStringContainsString(
            'X-Tag: foo',
            $sentMessage->toString(),
        );

        self::assertTrue($mailable->hasTag('test'));
        self::assertTrue($mailable->hasTag('foo'));
        self::assertFalse($mailable->hasTag('bar'));
        await $mailable->assertHasTag('test');
        await $mailable->assertHasTag('foo');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasTag('bar'),
            "Did not see expected tag in email tags.\nExpected: [bar]\nActual: [test, foo]",
        );
    }

    public function testItCanAttachMultipleFiles(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->attachMany(vec[
            '/forge.svg',
            tuple(
                '/vapor.svg',
                shape('as' => 'Vapor Logo.svg', 'mime' => 'text/css'),
            ),
            new MailMailableTestAttachable(
                Attachment::fromPath('/foo.jpg')->as('bar')
                    ->withMime('image/png'),
            ),
        ]);

        self::assertCount(3, $mailable->attachments);
        self::assertSame(
            shape('file' => '/forge.svg', 'options' => shape()),
            $mailable->attachments[0],
        );
        self::assertSame(
            shape(
                'file' => '/vapor.svg',
                'options' => shape(
                    'as' => 'Vapor Logo.svg',
                    'mime' => 'text/css',
                ),
            ),
            $mailable->attachments[1],
        );
        self::assertSame(
            shape(
                'file' => '/foo.jpg',
                'options' => shape('as' => 'bar', 'mime' => 'image/png'),
            ),
            $mailable->attachments[2],
        );
    }

    public function testItAttachesFilesViaAttachableContractFromPath(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->attach(new MailMailableTestAttachable(
            Attachment::fromPath('/foo.jpg')->as('bar')->withMime('image/png'),
        ));

        self::assertSame(
            shape(
                'file' => '/foo.jpg',
                'options' => shape('as' => 'bar', 'mime' => 'image/png'),
            ),
            $mailable->attachments[0],
        );
    }

    public function testItAttachesFilesViaAttachableContractFromData(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();

        $mailable->attach(new MailMailableTestAttachable(
            Attachment::fromData(() ==> 'bar', 'foo.jpg')
                ->withMime('image/png'),
        ));

        self::assertSame(
            shape(
                'data' => 'bar',
                'name' => 'foo.jpg',
                'options' => shape('mime' => 'image/png'),
            ),
            $mailable->rawAttachments[0],
        );
    }

    public function testItCanJitNameAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $unnamedAttachable = new MailMailableTestAttachable(
            Attachment::fromData(() ==> 'bar')->withMime('image/png'),
        );

        $mailable->attach($unnamedAttachable, shape('as' => 'foo.jpg'));

        self::assertSame(
            shape(
                'data' => 'bar',
                'name' => 'foo.jpg',
                'options' => shape('mime' => 'image/png'),
            ),
            $mailable->rawAttachments[0],
        );
    }

    public function testHasAttachmentWithJitNamedAttachment(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $unnamedAttachable = new MailMailableTestAttachable(
            Attachment::fromData(() ==> 'bar')->withMime('image/png'),
        );

        $mailable->attach($unnamedAttachable, shape('as' => 'foo.jpg'));

        self::assertTrue(
            $mailable->hasAttachment(
                $unnamedAttachable,
                shape('as' => 'foo.jpg'),
            ),
        );
    }

    public async function testHasAttachmentWithEnvelopeAttachments(
    ): Awaitable<void> {
        $mailable = new MailMailableTestEnvelopeAttachmentsMailable();
        $unnamedAttachable =
            new MailMailableTestAttachable(Attachment::fromData(() ==> 'bar'));

        await $mailable->render();

        self::assertFalse($mailable->hasAttachment($unnamedAttachable));
        self::assertFalse(
            $mailable->hasAttachment(
                $unnamedAttachable,
                shape('as' => 'foo.jpg'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                $unnamedAttachable,
                shape('mime' => 'image/png'),
            ),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                $unnamedAttachable,
                shape('as' => 'foo.jpg', 'mime' => 'image/png'),
            ),
        );
    }

    public function testItCanCheckForPathBasedAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach('foo.jpg');

        self::assertTrue($mailable->hasAttachment('foo.jpg'));
        self::assertTrue(
            $mailable->hasAttachment(Attachment::fromPath('foo.jpg')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('foo.jpg')),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('foo.jpg', shape('mime' => 'text/css')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('foo.jpg')->withMime('text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('foo.jpg')->withMime('text/css'),
                ),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach('bar.jpg', shape('mime' => 'text/css'));

        self::assertTrue(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/css')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/css'),
            ),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/css'),
                ),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/html')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/html'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/html'),
                ),
            ),
        );
    }

    public function testItCanCheckForAttachmentBasedAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(Attachment::fromPath('foo.jpg'));

        self::assertTrue($mailable->hasAttachment('foo.jpg'));
        self::assertTrue(
            $mailable->hasAttachment(Attachment::fromPath('foo.jpg')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('foo.jpg')),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('foo.jpg', shape('mime' => 'text/css')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('foo.jpg')->withMime('text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('foo.jpg')->withMime('text/css'),
                ),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(
            Attachment::fromPath('bar.jpg')->withMime('text/css'),
        );

        self::assertTrue(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/css')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/css'),
            ),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/css'),
                ),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/html')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/html'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/html'),
                ),
            ),
        );
    }

    public function testItCanCheckForAttachableBasedAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(
            new MailMailableTestAttachable(Attachment::fromPath('foo.jpg')),
        );

        self::assertTrue($mailable->hasAttachment('foo.jpg'));
        self::assertTrue(
            $mailable->hasAttachment(Attachment::fromPath('foo.jpg')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('foo.jpg')),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('foo.jpg', shape('mime' => 'text/css')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('foo.jpg')->withMime('text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('foo.jpg')->withMime('text/css'),
                ),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(new MailMailableTestAttachable(
            Attachment::fromPath('bar.jpg')->withMime('text/css'),
        ));

        self::assertTrue(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/css')),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/css'),
            ),
        );
        self::assertTrue(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/css'),
                ),
            ),
        );

        self::assertFalse($mailable->hasAttachment('bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachment(Attachment::fromPath('bar.jpg')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(Attachment::fromPath('bar.jpg')),
            ),
        );

        self::assertFalse(
            $mailable->hasAttachment('bar.jpg', shape('mime' => 'text/html')),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                Attachment::fromPath('bar.jpg')->withMime('text/html'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachment(
                new MailMailableTestAttachable(
                    Attachment::fromPath('bar.jpg')->withMime('text/html'),
                ),
            ),
        );
    }

    public function testItCanCheckForDataBasedAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attachData('data', 'foo.jpg');

        self::assertTrue($mailable->hasAttachedData('data', 'foo.jpg'));
        self::assertFalse($mailable->hasAttachedData('xxxx', 'foo.jpg'));
        self::assertFalse($mailable->hasAttachedData('data', 'bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachedData(
                'data',
                'foo.jpg',
                shape('mime' => 'text/css'),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attachData('data', 'bar.jpg', shape('mime' => 'text/css'));

        self::assertTrue(
            $mailable->hasAttachedData(
                'data',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachedData(
                'xxxx',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse($mailable->hasAttachedData('data', 'bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachedData(
                'data',
                'bar.jpg',
                shape('mime' => 'text/html'),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(Attachment::fromData(() ==> 'data', 'foo.jpg'));

        self::assertTrue($mailable->hasAttachedData('data', 'foo.jpg'));
        self::assertFalse($mailable->hasAttachedData('xxxx', 'foo.jpg'));
        self::assertFalse($mailable->hasAttachedData('data', 'bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachedData(
                'data',
                'foo.jpg',
                shape('mime' => 'text/css'),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attach(
            Attachment::fromData(() ==> 'data', 'bar.jpg')
                ->withMime('text/css'),
        );

        self::assertTrue(
            $mailable->hasAttachedData(
                'data',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachedData(
                'xxxx',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse($mailable->hasAttachedData('data', 'bar.jpg'));
        self::assertFalse(
            $mailable->hasAttachedData(
                'data',
                'bar.jpg',
                shape('mime' => 'text/html'),
            ),
        );
    }

    public function testItCanCheckForStorageBasedAttachments(): void {
        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attachFromStorageDisk('disk', '/path/to/foo.jpg');

        self::assertTrue(
            $mailable->hasAttachmentFromStorageDisk('disk', '/path/to/foo.jpg'),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk('xxxx', '/path/to/foo.jpg'),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk('disk', 'bar.jpg'),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'bar.jpg',
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                null,
                shape('mime' => 'text/css'),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attachFromStorageDisk('disk', '/path/to/foo.jpg', 'bar.jpg');

        self::assertTrue(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'bar.jpg',
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'xxxx',
                '/path/to/foo.jpg',
                'bar.jpg',
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                'bar.jpg',
                'bar.jpg',
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'foo.jpg',
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );

        $mailable = new MailMailableTestWelcomeMailableStub();
        $mailable->attachFromStorageDisk(
            'disk',
            '/path/to/foo.jpg',
            'bar.jpg',
            shape('mime' => 'text/css'),
        );

        self::assertTrue(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'xxxx',
                '/path/to/foo.jpg',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                'bar.jpg',
                'bar.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'foo.jpg',
                shape('mime' => 'text/css'),
            ),
        );
        self::assertFalse(
            $mailable->hasAttachmentFromStorageDisk(
                'disk',
                '/path/to/foo.jpg',
                'bar.jpg',
                shape('mime' => 'text/html'),
            ),
        );
    }

    public async function testAssertHasNoAttachments(): Awaitable<void> {
        $mailable = new MailMailableTestEmptyMailable();

        await $mailable->assertHasNoAttachments();

        $mailableWithAttachment = new MailMailableTestAttachMailable();

        try {
            await $mailableWithAttachment->assertHasNoAttachments();
            self::fail('Expected the assertion to fail.');
        } catch (\HH\InvariantException $e) {
            self::assertStringContainsString(
                'Expected no attachments',
                $e->getMessage(),
            );
        }
    }

    public async function testAssertHasAttachment(): Awaitable<void> {
        $mailable = new MailMailableTestEmptyMailable();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasAttachment('/path/to/foo.jpg'),
            'Did not find the expected attachment.',
        );

        $mailable = new MailMailableTestAttachMailable();

        await $mailable->assertHasAttachment('/path/to/foo.jpg');
    }

    public async function testAssertHasAttachedData(): Awaitable<void> {
        $mailable = new MailMailableTestEmptyMailable();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $mailable->assertHasAttachedData('data', 'foo.jpg'),
            'Did not find the expected attachment.',
        );

        $mailable = new MailMailableTestAttachDataMailable();

        await $mailable->assertHasAttachedData('data', 'foo.jpg');
    }

    public async function testAssertHasAttachmentFromStorage(
    ): Awaitable<void> {
        $mailable = new MailMailableTestEmptyMailable();

        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==>
                $mailable->assertHasAttachmentFromStorage('/path/to/foo.jpg'),
            'Did not find the expected attachment.',
        );

        $mailable = new MailMailableTestAttachFromStorageMailable();

        await $mailable->assertHasAttachmentFromStorage('/path/to/foo.jpg');
    }

    public async function testAssertHasSubject(): Awaitable<void> {
        $mailable = new MailMailableTestEmptyMailable();

        try {
            await $mailable->assertHasSubject('Foo Subject');
            self::fail('Expected the assertion to fail.');
        } catch (\HH\InvariantException $e) {
            self::assertStringContainsString(
                "Email subject does not match expected value.\nExpected: [Foo Subject]\nActual:",
                $e->getMessage(),
            );
        }

        $mailable = new MailMailableTestSubjectMailable();

        await $mailable->assertHasSubject('Foo Subject');
    }

    public async function testMailableHeadersGetSent(): Awaitable<void> {
        $mailer = new Mailer('array', new ArrayTransport());

        $mailable = new MailMailableTestHeadersStub();
        $mailable->to('hello@laravel.com');
        $mailable->from('taylor@laravel.com');
        $mailable->html('test content');

        $sentMessage = await $mailer->send($mailable) as nonnull;

        self::assertSame(
            'custom-message-id@example.com',
            $sentMessage->getMessageId(),
        );

        $headers = $sentMessage->getOriginalMessage()->getHeaders();
        self::assertTrue($headers->has('references'));
        $references = $headers->get('references') as UnstructuredHeader;
        self::assertSame('References', $references->getName());
        self::assertSame(
            '<previous-message@example.com>',
            $references->getValue(),
        );

        self::assertTrue($headers->has('x-custom-header'));
        $custom = $headers->get('x-custom-header') as UnstructuredHeader;
        self::assertSame('X-Custom-Header', $custom->getName());
        self::assertSame('Custom Value', $custom->getValue());
    }

    public async function testMailableAttributesInBuild(): Awaitable<void> {
        $mailable = new MailMailableTestAttributesMailable();

        await $mailable->assertTo('hello@laravel.com');
        await $mailable->assertHasReplyTo('taylor@laravel.com');
        await $mailable->assertHasCc('cc@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasBcc('bcc@laravel.com', 'Taylor Otwell');
        await $mailable->assertHasTag('test-tag');
        await $mailable->assertHasMetadata('origin', 'test-suite');
        await $mailable->assertHasMetadata('user_id', 1);
        await $mailable->assertHasSubject('test subject');
    }

    public async function testMailablesCanBeTapped(): Awaitable<void> {
        $mail = new MailMailableTestWelcomeMailableStub();

        $mail->tap(
            $mailable ==> $mailable->to('taylor@laravel.com', 'Taylor Otwell'),
        );
        $mail->tap($mailable ==> $mailable->subject('Test Subject!'));

        $mailable = await $mail->assertTo('taylor@laravel.com');
        await $mailable->assertHasSubject('Test Subject!');
    }
}

final class MailMailableTestHeadersStub extends Mailable {
    <<__Override>>
    public function headers(): Headers {
        return new Headers(
            'custom-message-id@example.com',
            vec['previous-message@example.com'],
            dict['X-Custom-Header' => 'Custom Value'],
        );
    }
}

final class MailMailableTestWelcomeMailableStub extends Mailable {
    public string $framework = 'Laravel';

    // Build the message.
    <<__Override>>
    public async function build(): Awaitable<void> {
        $this->with('first_name', 'Taylor')
            ->with('lastName', 'Otwell');
    }

    // Laravel adds the public properties to the view data.
    <<__Override>>
    public function buildViewData(): dict<string, mixed> {
        return Dict\merge(
            parent::buildViewData(),
            dict['framework' => $this->framework],
        );
    }
}

final class MailMailableTestAttachable implements Attachable {
    public function __construct(protected Attachment $attachment) {}

    public function toMailAttachment(): Attachment {
        return $this->attachment;
    }
}

final class MailMailableTestEnvelopeAttachmentsMailable extends Mailable {
    <<__Override>>
    public function envelope(): Envelope {
        return new Envelope();
    }

    <<__Override>>
    public function attachments(): vec<Attachable> {
        return vec[
            Attachment::fromData(() ==> 'bar')
                ->withMime('image/png')
                ->as('foo.jpg'),
        ];
    }
}

final class MailMailableTestEmptyMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        //
    }
}

final class MailMailableTestAttachMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->attach('/path/to/foo.jpg');
    }
}

final class MailMailableTestAttachDataMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->attachData('data', 'foo.jpg');
    }
}

final class MailMailableTestAttachFromStorageMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->attachFromStorage('/path/to/foo.jpg');
    }
}

final class MailMailableTestSubjectMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->subject('Foo Subject');
    }
}

final class MailMailableTestAttributesMailable extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->to('hello@laravel.com')
            ->replyTo('taylor@laravel.com')
            ->cc('cc@laravel.com', 'Taylor Otwell')
            ->bcc('bcc@laravel.com', 'Taylor Otwell')
            ->tag('test-tag')
            ->metadata('origin', 'test-suite')
            ->metadata('user_id', 1)
            ->subject('test subject');
    }
}

<<__EntryPoint>>
async function laravel_mail_mailable_test(): Awaitable<void> {
    await (new MailMailableTest())->run();
}
