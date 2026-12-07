namespace Illuminate\Cache\Events;

final class CacheHit extends CacheEvent {
    public function __construct(
        ?string $storeName,
        string $key,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public mixed $value,
        vec<string> $tags = vec[],
    ) {
        parent::__construct($storeName, $key, $tags);
    }
}
