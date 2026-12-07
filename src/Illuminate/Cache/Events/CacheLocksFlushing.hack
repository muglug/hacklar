namespace Illuminate\Cache\Events;

final class CacheLocksFlushing {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public function __construct(public ?string $storeName) {}
}
