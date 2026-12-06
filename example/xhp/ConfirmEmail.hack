namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, input, main, p};

final xhp class confirm_email extends Core\element {
    attribute
        string email @required,
        string code @required,
        string csrf @required;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <main>
                <h1>Confirm your email address</h1>
                <p>Set your verified email address to {$this->:email}.</p>
                <form action="/account/email/confirm" method="post">
                    <input type="hidden" name="_token" value={$this->:csrf} />
                    <input type="hidden" name="email" value={$this->:email} />
                    <input type="hidden" name="token" value={$this->:code} />
                    <button>Confirm email change</button>
                </form>
            </main>;
    }
}
