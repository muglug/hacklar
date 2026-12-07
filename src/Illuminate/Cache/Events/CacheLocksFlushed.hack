namespace Illuminate\Cache\Events;

final class CacheLocksFlushed {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public function __construct(public ?string $storeName) {}
}
