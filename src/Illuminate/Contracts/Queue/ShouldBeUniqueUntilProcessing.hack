namespace Illuminate\Contracts\Queue;

// Marks a unique job whose lock is released when processing starts.
/* HAKANA_IGNORE[UnusedInterface] Laravel's marker, for application classes. */
interface ShouldBeUniqueUntilProcessing extends ShouldBeUnique {}
