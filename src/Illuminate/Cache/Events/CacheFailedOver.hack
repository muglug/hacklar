namespace Illuminate\Cache\Events;

final class CacheFailedOver {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?string $storeName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Throwable $exception,
    ) {}
}
