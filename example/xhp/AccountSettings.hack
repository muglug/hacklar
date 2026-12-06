namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, h2, input, label, main, p};

final xhp class account_settings extends Core\element {
    attribute
        string email @required,
        string csrf @required;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <main>
                <h1>Account settings</h1>
                <p>{$this->:email}</p>
                <h2>Change email address</h2>
                <form method="post" action="/account/email">
                    <input type="hidden" name="_token" value={$this->:csrf} />
                    <label>New email address <input
                            name="email"
                            type="email"
                            autocomplete="email"
                            required={true}
                        />
                    </label>
                    <label>Current password <input
                            name="current_password"
                            type="password"
                            autocomplete="current-password"
                            required={true}
                        />
                    </label>
                    <button>Send confirmation email</button>
                </form>
                <h2>Other devices</h2>
                <form method="post" action="/account/sessions/logout-others">
                    <input type="hidden" name="_token" value={$this->:csrf} />
                    <label>Current password <input
                            name="current_password"
                            type="password"
                            autocomplete="current-password"
                            required={true}
                        />
                    </label>
                    <button>Sign out other devices</button>
                </form>
            </main>;
    }
}
