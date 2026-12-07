namespace Illuminate\Contracts\Events;

/**
 * Events implementing this wait for the current transaction to commit
 * before their listeners run: the transaction passed to dispatch(), or the
 * one the dispatcher's transaction manager resolver returns.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel API for application events. */
interface ShouldDispatchAfterCommit {}
