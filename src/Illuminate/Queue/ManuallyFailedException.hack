namespace Illuminate\Queue;

/**
 * Fails a job without further retries: a job's fail() without an
 * exception records it, and a handler may also throw it.
 */
final class ManuallyFailedException extends \RuntimeException {}
