namespace Illuminate\Container;

// Thrown by get() for a service the container has no entry for. PSR-11's
// NotFoundExceptionInterface has no Hack counterpart.
class EntryNotFoundException extends \Exception {}
