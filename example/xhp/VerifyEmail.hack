namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, input, main, p};

// Breeze's verify-email notice, with a form to send another link.
final xhp class verify_email extends Core\element {
    attribute
        string csrf @required,
        bool sent = false;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <main>
                <h1>Verify your email address</h1>
                <p>
                    Thanks for signing up! Before getting started, verify your
                    email address by clicking the link we just emailed to you.
                </p>
                {$this->:sent
                    ? <p role="status">
                        A new verification link has been sent to your email
                        address.
                    </p>
                    : null}
                <form method="post" action="/email/verification-notification">
                    <input type="hidden" name="_token" value={$this->:csrf} />
                    <button>Resend verification email</button>
                </form>
            </main>;
    }
}
