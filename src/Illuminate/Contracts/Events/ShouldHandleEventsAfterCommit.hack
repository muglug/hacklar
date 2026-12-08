namespace Illuminate\Contracts\Events;

/**
 * Laravel's marker for listeners that should run only after the current
 * transaction commits. Hack listeners are typed functions rather than
 * classes, so a listener opts in by registering through
 * Dispatcher::listenAfterCommit(); this interface is kept for listener
 * classes an application defines.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel API for application listeners. */
interface ShouldHandleEventsAfterCommit {}
