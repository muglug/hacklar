namespace Illuminate\Session;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel API for handlers that track whether the session row exists. */
interface ExistenceAwareInterface {
    // Set the existence state for the session.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's setter returns the handler. */
    public function setExists(bool $value): this;
}
