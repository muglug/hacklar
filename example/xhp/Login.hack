namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{a, button, form, h1, input, label, main, p};

final xhp class login extends Core\element {
    attribute
        string token @required,
        dict<string, string> providers @required;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        $view =
            <main>
                <h1>Sign in</h1>
                <form action="/login" method="post">
                    <input type="hidden" name="_token" value={$this->:token} />
                    <label>Email <input
                            name="email"
                            type="email"
                            autocomplete="username"
                        />
                    </label>
                    <label>
                        Password <input
                            name="password"
                            type="password"
                            autocomplete="current-password"
                            required={true}
                        />
                    </label>
                    <label>
                        <input
                            type="checkbox"
                            name="remember"
                            value="1"
                        /> Remember me</label>
                    <button>Sign in</button>
                </form>
                <p>
                    <a href="/account/reset/request">Forgot your password?</a>
                </p>
                <p><a href="/account/verify/request">Create an account</a></p>
            </main>;
        foreach ($this->:providers as $provider => $label)
            $view->appendChild(
                <p><a href={'/auth/'.$provider}>Continue with {$label}</a></p>,
            );
        return $view;
    }
}
