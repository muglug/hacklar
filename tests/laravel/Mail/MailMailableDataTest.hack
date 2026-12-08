namespace Hacklar\Test\Laravel\Mail;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Mail\MailView;
use type Illuminate\Mail\Mailable;

/**
 * Port of laravel/framework tests/Mail/MailMailableDataTest.php.
 *
 * Laravel's build() takes the stub's builder callback as an argument;
 * Mailable::build() takes none here, so MailMailableDataTestMailable runs
 * the callback through runBuilder(). The 'view' and 'text-view' names are
 * MailView callbacks. Nothing is left out.
 */
final class MailMailableDataTest extends TestCase {
    public function testMailableDataIsNotLost(): void {
        $view = self::named('view');
        $textView = self::named('text-view');

        $mailable = new MailMailableDataTestMailable();

        $testData = dict[
            'first_name' => 'James',
            '__laravel_mailable' => \get_class($mailable),
        ];

        $mailable->runBuilder($m ==> {
            $m->view($view, $testData);
        });
        self::assertSame($testData, $mailable->buildViewData());

        $mailable = new MailMailableDataTestMailable();
        $mailable->runBuilder($m ==> {
            $m->view($view, $testData)
                ->text($textView);
        });
        self::assertSame($testData, $mailable->buildViewData());
    }

    // A view that renders its name.
    private static function named(string $name): MailView {
        return async $_ ==> $name;
    }
}

final class MailMailableDataTestMailable extends Mailable {
    // Build the message with the given builder, as Laravel's stub does.
    public function runBuilder(
        (function(MailMailableDataTestMailable): void) $builder,
    ): void {
        $builder($this);
    }
}

<<__EntryPoint>>
async function laravel_mail_mailable_data_test(): Awaitable<void> {
    await (new MailMailableDataTest())->run();
}
