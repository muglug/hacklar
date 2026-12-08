namespace Illuminate\Support\Defer;

use type Illuminate\Support\Str;

/**
 * Laravel's DeferredCallback: a named callback to run after the response.
 * The callback is asynchronous, and invoke() stands in for __invoke.
 * DeferredCallbackCollection holds DeferredWork callbacks keyed by name
 * rather than these objects.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DeferredCallback {
    public string $name;

    public function __construct(
        public DeferredWork $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public bool $always = false,
    ) {
        $this->name = $name ?? Str::uuid();
    }

    public function name(string $name): this {
        $this->name = $name;
        return $this;
    }

    public function always(bool $always = true): this {
        $this->always = $always;
        return $this;
    }

    public async function invoke(): Awaitable<void> {
        $callback = $this->callback;
        await $callback();
    }
}
