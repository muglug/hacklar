namespace Illuminate\Support;

/**
 * Laravel's Illuminate\Support\HtmlString. As in Laravel, the HTML may be
 * null, which reads as the empty string.
 */
<<__Sealed(EncodedHtmlString::class)>>
class HtmlString
    implements \Illuminate\Contracts\Support\Htmlable, \StringishObject {
    // Create a new HTML string instance.
    public function __construct(protected ?string $html = '') {}

    // Get the HTML string.
    public function toHtml(): string {
        return $this->html ?? '';
    }

    // Determine if the given HTML string is empty.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isEmpty(): bool {
        return ($this->html ?? '') === '';
    }

    // Determine if the given HTML string is not empty.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    // Get the HTML string.
    public function __toString(): string {
        return $this->toHtml();
    }
}
