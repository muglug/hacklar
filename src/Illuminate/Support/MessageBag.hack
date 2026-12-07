namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Support\{
    Arrayable,
    MessageBag as MessageBagContract,
    MessageBagKeys,
    MessageBagMergeable,
    MessageBagMessages,
    MessageProvider,
};

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's MessageBag can be extended. */
class MessageBag
    implements
        MessageBagContract,
        MessageProvider,
        \Illuminate\Contracts\Support\Jsonable,
        \JsonSerializable {
    protected dict<arraykey, vec<string>> $messages = dict[];
    protected string $format = ':message';

    // Each value is a message, a list of messages, or an Arrayable of
    // them, such as a Collection.
    public function __construct(dict<arraykey, mixed> $messages = dict[]) {
        foreach ($messages as $key => $value) {
            if ($value is Arrayable<_, _>) $value = $value->toArray();
            $list = $value is Traversable<_>
                ? Vec\map($value, $message ==> $message as string)
                : vec[$value as string];
            $this->messages[self::normalizeKey($key)] = Vec\unique($list);
        }
    }

    public function keys(): vec<arraykey> {
        return Vec\keys($this->messages);
    }

    public function add(arraykey $key, string $message): this {
        $key = self::normalizeKey($key);
        if ($this->isUnique($key, $message)) {
            $messages = $this->messages[$key] ?? vec[];
            $messages[] = $message;
            $this->messages[$key] = $messages;
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function addIf(bool $boolean, arraykey $key, string $message): this {
        return $boolean ? $this->add($key, $message) : $this;
    }

    protected function isUnique(arraykey $key, string $message): bool {
        $messages = $this->messages[self::normalizeKey($key)] ?? null;
        return $messages is null || !C\contains($messages, $message);
    }

    // array_merge_recursive: lists under the same string key are joined,
    // and integer keys are appended.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function merge(MessageBagMergeable $messages): this {
        if ($messages is MessageProvider)
            $messages = $messages->getMessageBag()->getMessages();
        foreach ($messages as $key => $list) {
            $key = self::normalizeKey($key);
            if ($key is int) {
                $next = 0;
                foreach ($this->messages as $existing => $_) {
                    if ($existing is int && $existing >= $next)
                        $next = $existing + 1;
                }
                $this->messages[$next] = $list;
            } else {
                $this->messages[$key] =
                    Vec\concat($this->messages[$key] ?? vec[], $list);
            }
        }
        return $this;
    }

    public function has(?MessageBagKeys $key, arraykey ...$more): bool {
        if ($this->isEmpty()) return false;
        if ($key is null) return $this->any();
        return C\every(
            self::keyList($key, $more),
            $key ==> $this->first($key) !== '',
        );
    }

    public function hasAny(
        ?MessageBagKeys $keys = vec[],
        arraykey ...$more
    ): bool {
        if ($this->isEmpty()) return false;
        if ($keys is null) return $this->has(null);
        return C\any(self::keyList($keys, $more), $key ==> $this->has($key));
    }

    public function missing(MessageBagKeys $key, arraykey ...$more): bool {
        return !$this->hasAny(self::keyList($key, $more));
    }

    public function first(
        ?arraykey $key = null,
        ?string $format = null,
    ): string {
        $messages =
            $key is null ? $this->all($format) : $this->get($key, $format);
        if ($messages is vec<_>) return C\first($messages) ?? '';
        foreach ($messages as $list)
            return C\first($list) ?? '';
        return '';
    }

    public function get(
        arraykey $key,
        ?string $format = null,
    ): MessageBagMessages {
        $key = self::normalizeKey($key);
        if (C\contains_key($this->messages, $key)) {
            return $this->transform(
                $this->messages[$key],
                $this->checkFormat($format),
                $key,
            );
        }
        if ($key is string && Str\contains($key, '*'))
            return $this->getMessagesForWildcardKey($key, $format);
        return vec[];
    }

    protected function getMessagesForWildcardKey(
        string $key,
        ?string $format,
    ): dict<arraykey, vec<string>> {
        $pattern = '#^'.
            Str\replace(\preg_quote($key, '#') as string, '\\*', '.*').
            '\\z#u';
        return Dict\map_with_key(
            Dict\filter_with_key(
                $this->messages,
                ($messageKey, $_) ==> $key === (string)$messageKey ||
                    /* HAKANA_IGNORE[NonLiteralRegex] Str::is on the requested key. */
                    \preg_match($pattern, (string)$messageKey) === 1,
            ),
            ($messageKey, $messages) ==> $this->transform(
                $messages,
                $this->checkFormat($format),
                $messageKey,
            ),
        );
    }

    public function all(?string $format = null): vec<string> {
        $format = $this->checkFormat($format);
        $all = vec[];
        foreach ($this->messages as $key => $messages) {
            foreach ($this->transform($messages, $format, $key) as $message)
                $all[] = $message;
        }
        return $all;
    }

    // array_unique: the first of each message, keyed by its position.
    public function unique(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's optional format. */
        ?string $format = null,
    ): dict<int, string> {
        $unique = dict[];
        foreach ($this->all($format) as $index => $message) {
            if (!C\contains($unique, $message)) $unique[$index] = $message;
        }
        return $unique;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function forget(arraykey $key): this {
        unset($this->messages[self::normalizeKey($key)]);
        return $this;
    }

    // str_replace with arrays: :message first, then :key in the result.
    protected function transform(
        vec<string> $messages,
        string $format,
        arraykey $messageKey,
    ): vec<string> {
        if ($format === ':message') return $messages;
        return Vec\map(
            $messages,
            $message ==> Str\replace(
                Str\replace($format, ':message', $message),
                ':key',
                (string)$messageKey,
            ),
        );
    }

    protected function checkFormat(?string $format): string {
        return $format is null || $format === '' ? $this->format : $format;
    }

    public function messages(): dict<arraykey, vec<string>> {
        return $this->messages;
    }

    public function getMessages(): dict<arraykey, vec<string>> {
        return $this->messages();
    }

    public function getMessageBag(): this {
        return $this;
    }

    public function getFormat(): string {
        return $this->format;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setFormat(string $format = ':message'): this {
        $this->format = $format;
        return $this;
    }

    public function isEmpty(): bool {
        return !$this->any();
    }

    public function isNotEmpty(): bool {
        return $this->any();
    }

    public function any(): bool {
        return $this->count() > 0;
    }

    public function count(): int {
        return C\count(Vec\flatten(vec($this->messages)));
    }

    public function toArray(): dict<arraykey, vec<string>> {
        return $this->getMessages();
    }

    public function jsonSerialize(): dict<arraykey, vec<string>> {
        return $this->toArray();
    }

    public function toJson(int $options = 0): string {
        return \json_encode($this->jsonSerialize(), $options) as string;
    }

    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    public function __toString(): string {
        return $this->toJson();
    }

    // A PHP array key: a decimal integer string, such as "1" for the
    // first error of a top-level list, is the integer.
    private static function normalizeKey(arraykey $key): arraykey {
        if ($key is int) return $key;
        $int = (int)$key;
        return (string)$int === $key ? $int : $key;
    }

    private static function keyList(
        MessageBagKeys $key,
        vec<arraykey> $more,
    ): vec<arraykey> {
        return $key is vec<_> ? $key : Vec\concat(vec[$key], $more);
    }
}
