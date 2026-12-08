namespace Illuminate\Queue\Attributes;

// Fails a job class's job, without further retries, when it times out.
final class FailOnTimeout implements \HH\ClassAttribute {}
