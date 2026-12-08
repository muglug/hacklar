namespace Illuminate\Contracts\Broadcasting;

/**
 * Queued broadcasts of events implementing this hold a unique lock until
 * the broadcast runs. The lock's ID, duration and cache come from
 * HackCompat\Broadcasting\UniqueBroadcast when the event implements it.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's marker, for application events. */
interface ShouldBeUnique {}
