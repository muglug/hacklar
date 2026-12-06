namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{a, body, code, div, h1, head, html, p, title};

final xhp class account_mail extends Core\element {
    attribute
        string subject @required,
        string url @required,
        string code @required;

    public static function document(
        string $subject,
        string $url,
        string $code,
    ): html {
        return
            <html lang="en">
                <head><title>{$subject}</title></head>
                <body>
                    <account_mail subject={$subject} url={$url} code={$code} />
                </body>
            </html>;
    }
    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <div>
                <h1>{$this->:subject}</h1>
                <p>
                    <a href={$this->:url}>
                        {$this->:subject}
                    </a> within 30 minutes. If asked, enter this code.</p>
                <p><code>{$this->:code}</code></p>
            </div>;
    }
}
