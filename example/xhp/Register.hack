namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{a, button, form, h1, input, label, main, p};

// Breeze's registration page: an address and a password.
final xhp class register_account extends Core\element {
    attribute string token @required;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <main>
                <h1>Create your account</h1>
                <form method="post" action="/register">
                    <input type="hidden" name="_token" value={$this->:token} />
                    <label>Email <input
                            name="email"
                            type="email"
                            autocomplete="username"
                            required={true}
                        />
                    </label>
                    <label>Password <input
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
                    <button>Register</button>
                </form>
                <p><a href="/login">Already registered?</a></p>
            </main>;
    }
}
