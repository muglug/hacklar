namespace Illuminate\Contracts\Broadcasting;

// Events implementing this are broadcast at once instead of being queued.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's marker, for application events. */
interface ShouldBroadcastNow extends ShouldBroadcast {}
