namespace Illuminate\Cache\Events;

final class CacheFlushFailed {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?string $storeName,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel event payload. */
        public vec<string> $tags = vec[],
    ) {}

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the event. */
    public function setTags(vec<string> $tags): this {
        $this->tags = $tags;
        return $this;
    }
}
