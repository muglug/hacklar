namespace App\Views;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\Core\frag;
use type Facebook\XHP\HTML\{a, h1};

final xhp class home extends Core\element {
    attribute
        string title @required,
        string directory-url @required;

    /* HAKANA_IGNORE[UnusedInheritedMethod] XHP calls this override during rendering. */
    <<__Override>>
    protected async function renderAsync(): Awaitable<Core\node> {
        return
            <frag>
                <h1>{$this->:title}</h1>
                <a href={$this->:directory-url}>People directory</a>
            </frag>;
    }
}
