namespace Illuminate\Console\Scheduling;

// A mutex that can be pointed at a named cache store.
interface CacheAware {
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function useStore(?string $store): this;
}
