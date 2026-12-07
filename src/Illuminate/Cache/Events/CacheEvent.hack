namespace Illuminate\Cache\Events;

abstract class CacheEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?string $storeName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $key,
        public vec<string> $tags = vec[],
    ) {}

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the event. */
    public function setTags(vec<string> $tags): this {
        $this->tags = $tags;
        return $this;
    }
}
