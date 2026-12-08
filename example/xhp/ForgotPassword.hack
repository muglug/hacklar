namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, input, label, main, p};

// Breeze's forgot-password page: the address to send a reset link to.
final xhp class forgot_password extends Core\element {
    attribute
        string token @required,
        ?string status;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        $status = $this->:status;
        return
            <main>
                <h1>Reset your password</h1>
                {$status is null ? null : <p role="status">{$status}</p>}
                <p>
                    Enter your email address and we will email you a password
                    reset link.
                </p>
                <form method="post" action="/forgot-password">
                    <input type="hidden" name="_token" value={$this->:token} />
                    <label>Email <input
                            name="email"
                            type="email"
                            autocomplete="email"
                            required={true}
                        />
                    </label>
                    <button>Email password reset link</button>
                </form>
            </main>;
    }
}
