namespace Illuminate\Cache\Events;

final class KeyWriteFailed extends CacheEvent {
    public function __construct(
        ?string $storeName,
        string $key,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public mixed $value,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?int $seconds = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel event payload. */
        vec<string> $tags = vec[],
    ) {
        parent::__construct($storeName, $key, $tags);
    }
}
