namespace Illuminate\Contracts\Validation;

// Laravel's Illuminate\Contracts\Validation\DataAwareRule.
interface DataAwareRule {
    // Set the data under validation.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function setData(dict<arraykey, mixed> $data): this;
}
