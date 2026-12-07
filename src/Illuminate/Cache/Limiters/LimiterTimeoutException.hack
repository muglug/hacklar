namespace Illuminate\Cache\Limiters;

// Thrown when a concurrency slot cannot be had within the timeout.
final class LimiterTimeoutException extends \Exception {}
