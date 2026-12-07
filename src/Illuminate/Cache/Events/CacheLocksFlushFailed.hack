namespace Illuminate\Cache\Events;

final class CacheLocksFlushFailed {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public function __construct(public ?string $storeName) {}
}
