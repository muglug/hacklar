namespace Illuminate\Contracts\Support;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Htmlable {
    // Get content as a string of HTML.
    public function toHtml(): string;
}
