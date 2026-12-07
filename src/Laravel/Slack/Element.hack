namespace Laravel\Slack;

// An interactive element, in an Actions block or a section's accessory.
interface Element {
    public function element(): dict<string, mixed>;
}
