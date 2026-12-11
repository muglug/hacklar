namespace Illuminate\Testing\Fluent\Concerns;

use type Illuminate\Testing\Fluent\AssertableJson;

// Laravel's Debugging over the Dumpable trait: dump() var_dumps the prop
// and dd() dumps it and exits. Dumpable's variadic dd() would pass the
// prop untyped, so dd() takes the prop as dump() does.
trait Debugging {
    abstract protected function prop(?string $key = null): mixed;

    // Dumps the given props.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(?string $prop = null): this {
        \var_dump($this->prop($prop));
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(?string $prop = null): noreturn {
        $this->dump($prop);
        exit(1);
    }
}
