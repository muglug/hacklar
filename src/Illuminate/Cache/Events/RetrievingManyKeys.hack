namespace Illuminate\Cache\Events;

final class RetrievingManyKeys extends CacheEvent {
    public function __construct(
        ?string $storeName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<string> $keys,
        vec<string> $tags = vec[],
    ) {
        parent::__construct($storeName, $keys[0] ?? '', $tags);
    }
}
