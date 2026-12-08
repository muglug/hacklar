namespace Illuminate\Testing\Fluent\Concerns;

use type Illuminate\Testing\Fluent\AssertableJson;

// Laravel's Debugging over the Dumpable trait: dump() var_dumps the prop;
// dd() is not ported.
trait Debugging {
    abstract protected function prop(?string $key = null): mixed;

    // Dumps the given props.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dump(?string $prop = null): this {
        \var_dump($this->prop($prop));
        return $this;
    }
}
