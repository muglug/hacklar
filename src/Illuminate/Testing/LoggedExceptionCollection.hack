namespace Illuminate\Testing;

// The exceptions the handler reported during a test request.
final class LoggedExceptionCollection
    extends \Illuminate\Support\Collection<int, \Throwable> {}
