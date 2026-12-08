namespace Illuminate\Mail\Mailables;

use namespace HH\Lib\Dict;
use type Illuminate\Contracts\Mail\MailView;

// with() takes one key and its value or a dict of data.
case type ViewDataKey = string | dict<string, mixed>;

/**
 * Laravel's Content names Blade views. Without a view factory, view, html
 * and text are callbacks that render the body from the view data
 * (MailView), and htmlString is ready HTML. Markdown views need Blade
 * components and are not ported.
 */
final class Content {
    use \Illuminate\Support\Traits\Conditionable;

    // Create a new content definition.
    public function __construct(
        public ?MailView $view = null,
        public ?MailView $html = null,
        public ?MailView $text = null,
        public dict<string, mixed> $with = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public ?string $htmlString = null,
    ) {}

    // Set the view for the message.
    public function view(MailView $view): this {
        $this->view = $view;
        return $this;
    }

    // Set the view for the message.
    public function html(MailView $view): this {
        return $this->view($view);
    }

    // Set the plain text view for the message.
    public function text(MailView $view): this {
        $this->text = $view;
        return $this;
    }

    // Set the pre-rendered HTML for the message.
    public function htmlString(string $html): this {
        $this->htmlString = $html;
        return $this;
    }

    // Add a piece of view data to the message, or merge a dict of data.
    public function with(ViewDataKey $key, mixed $value = null): this {
        if ($key is string) $this->with[$key] = $value;
        else $this->with = Dict\merge($this->with, $key);
        return $this;
    }
}
