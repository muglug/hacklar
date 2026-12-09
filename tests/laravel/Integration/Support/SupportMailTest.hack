namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Mail\Mailable;
use type Illuminate\Support\Facades\{Facade, Mail};

final class SupportMailTestTestMail extends Mailable {}

/**
 * Port of laravel/framework tests/Integration/Support/SupportMailTest.php.
 *
 * Mail::fake() swaps the facade's mailer for the mail fake over an empty
 * container application.
 *
 * Left out:
 * - testItRegisterAndCallMacros and testItRegisterAndCallMacrosWhenFaked:
 *   macros are not ported.
 */
final class SupportMailTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(new Container());
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    public async function testEmailSent(): Awaitable<void> {
        Mail::fake();
        Mail::assertNothingSent();

        await Mail::to('hello@laravel.com')->send(
            new SupportMailTestTestMail(),
        );

        Mail::assertSent(SupportMailTestTestMail::class);
    }
}

<<__EntryPoint>>
async function laravel_integration_support_support_mail_test(
): Awaitable<void> {
    await (new SupportMailTest())->run();
}
