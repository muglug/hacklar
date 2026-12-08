namespace Illuminate\Foundation\Bus;

/**
 * Laravel's pending dispatch of a queued closure, which adds catch().
 * Closures cannot be serialized onto a queue in Hack; queued closures are
 * registered jobs (Illuminate\Events\QueuedClosure), so the failure
 * callback is the name of a chain catch callback registered with
 * HackCompat\Bus\BatchCallbacks::registerChainCatch, as PendingChain's
 * catch callbacks are.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class PendingClosureDispatch extends PendingDispatch {
    // Add a callback to be executed if the job fails.
    public function catch(string $callback): this {
        $callbacks = $this->job->chainCatchCallbacks ?? vec[];
        $callbacks[] = $callback;
        $this->job->chainCatchCallbacks = $callbacks;
        return $this;
    }
}
