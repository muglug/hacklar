namespace Illuminate\Contracts\Queue;

/**
 * A job told when the worker running it receives a termination signal.
 * Only the signals HHVM delivers to Hack handlers reach it.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
interface Interruptible {
    // Handle the interruption of the job.
    public function interrupted(int $signal): void;
}
