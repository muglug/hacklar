namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, input, label, main};

// Breeze's reset-password page, opened from the emailed link.
final xhp class reset_password extends Core\element {
    attribute
        string token @required,
        string reset-token @required,
        ?string email;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <main>
                <h1>Choose a new password</h1>
                <form method="post" action="/reset-password">
                    <input type="hidden" name="_token" value={$this->:token} />
                    <input
                        type="hidden"
                        name="token"
                        value={$this->:reset-token}
                    />
                    <label>Email <input
                            name="email"
                            type="email"
                            autocomplete="username"
                            value={$this->:email ?? ''}
                            required={true}
                        />
                    </label>
                    <label>New password <input
                            type="password"
                            name="password"
                            autocomplete="new-password"
                            required={true}
                        />
                    </label>
                    <label>Confirm password <input
                            type="password"
                            name="password_confirmation"
                            autocomplete="new-password"
                            required={true}
                        />
                    </label>
                    <button>Reset password</button>
                </form>
            </main>;
    }
}
