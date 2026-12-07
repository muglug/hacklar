namespace Laravel\Slack;

// An item of a Context block: Markdown or an Image.
interface ContextElement {
    public function contextElement(): dict<string, mixed>;
}
