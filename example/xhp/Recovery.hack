namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{button, form, h1, input, label, main, p};

final xhp class recovery extends Core\element {
    attribute
        string title @required,
        string token @required,
        bool request-code @required,
        string destination @required,
        ?string email,
        ?string email-code;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        $request = $this->:request-code;
        $email = $this->:email;
        $code = $this->:email-code;
        $form =
            <form method="post" action={$this->:destination}>
                <input type="hidden" name="_token" value={$this->:token} />
                {$email is null
                    ? <label>Email <input
                            name="email"
                            type="email"
                            autocomplete="email"
                            required={true}
                        />
                    </label>
                    : <input type="hidden" name="email" value={$email} />}
            </form>;
        if (!$request) {
            $form->appendChild(
                $code is null
                    ? <label>Email code <input
                            name="token"
                            autocomplete="one-time-code"
                            required={true}
                        />
                    </label>
                    : <input type="hidden" name="token" value={$code} />,
            );
            $form->appendChild(
                <label>New password <input
                        type="password"
                        name="password"
                        autocomplete="new-password"
                        required={true}
                    />
                </label>,
            );
        }
        $form->appendChild(
            <button>{$request ? 'Email me a code' : 'Save password'}</button>,
        );
        return
            <main>
                <h1>{$this->:title}</h1>
                {$request
                    ? <p>Enter your email address to request a code.</p>
                    : null}
                {$form}
            </main>;
    }
}
