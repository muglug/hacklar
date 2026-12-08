namespace Illuminate\Contracts\Pipeline;

// Laravel's Illuminate\Contracts\Pipeline\Hub. Pipelines are async here,
// so pipe() returns an Awaitable of the pipeline's result.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel pipeline contract. */
interface Hub {
    // Send an object through one of the available pipelines.
    public function pipe(
        mixed $object,
        ?string $pipeline = null,
    ): Awaitable<mixed>;
}
