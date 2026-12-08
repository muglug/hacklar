namespace Illuminate\Contracts\Support;

// Laravel's DeferringDisplayableValue: a value resolved when displayed.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for deferred display values. */
interface DeferringDisplayableValue {
    // Resolve the displayable value that the class is deferring.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveDisplayableValue(): mixed;
}
