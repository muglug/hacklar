namespace Illuminate\Contracts\Support;

// A key's messages, or for a wildcard key the messages of every key it
// matches.
case type MessageBagMessages = vec<string> | dict<arraykey, vec<string>>;
case type MessageBagKeys = arraykey | vec<arraykey>;
case type MessageBagMergeable = MessageProvider | dict<arraykey, vec<string>>;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for message bags. */
interface MessageBag extends Arrayable<arraykey, vec<string>>, \Countable {
    public function keys(): vec<arraykey>;
    public function add(arraykey $key, string $message): this;
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function merge(MessageBagMergeable $messages): this;
    public function has(?MessageBagKeys $key, arraykey ...$more): bool;
    public function first(
        ?arraykey $key = null,
        ?string $format = null,
    ): string;
    public function get(
        arraykey $key,
        ?string $format = null,
    ): MessageBagMessages;
    public function all(?string $format = null): vec<string>;
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function forget(arraykey $key): this;
    public function getMessages(): dict<arraykey, vec<string>>;
    public function getFormat(): string;
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setFormat(string $format = ':message'): this;
    public function isEmpty(): bool;
    public function isNotEmpty(): bool;
}
