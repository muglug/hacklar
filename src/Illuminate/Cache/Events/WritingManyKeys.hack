namespace Illuminate\Cache\Events;

final class WritingManyKeys extends CacheEvent {
    public function __construct(
        ?string $storeName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<string> $keys,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<mixed> $values,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?int $seconds = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel event payload. */
        vec<string> $tags = vec[],
    ) {
        parent::__construct($storeName, $keys[0] ?? '', $tags);
    }
}
