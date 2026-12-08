namespace Illuminate\Http\Resources\Json;

// The collection JsonResource::collection() builds for the resource class
// it collects.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's anonymous collections can be extended. */
class AnonymousResourceCollection extends ResourceCollection {
    // The collected class is optional only to keep the constructor
    // compatible with JsonResource's, which make() calls.
    public function __construct(
        mixed $resource,
        ?class<JsonResource> $collects = null,
    ) {
        $this->collects = $collects;
        parent::__construct($resource);
    }

    // Indicate that the collection keys should be preserved.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function preserveKeys(bool $value = true): this {
        $this->preserveKeys = $value;
        return $this;
    }
}
