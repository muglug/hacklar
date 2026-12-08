namespace HackCompat\Notifications;

// An Htmlable notification line, rendered into XHP without escaping, as
// Blade's {{ }} leaves Htmlable values unescaped.
final class TrustedHtml
    implements \Facebook\XHP\AlwaysValidChild, \Facebook\XHP\UnsafeRenderable {
    public function __construct(
        private \Illuminate\Contracts\Support\Htmlable $html,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function toHTMLStringAsync(): Awaitable<string> {
        return $this->html->toHtml();
    }
}
