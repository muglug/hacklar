namespace Illuminate\Broadcasting;

/**
 * A broadcaster failure. Hack-only: the code is the provider's HTTP status
 * when there is one, and the broadcast job fails at once on a client error
 * that a retry cannot fix (4xx other than 408 and 429).
 */
final class BroadcastException extends \RuntimeException {}
