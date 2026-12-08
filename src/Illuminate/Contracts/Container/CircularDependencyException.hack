namespace Illuminate\Contracts\Container;

// Thrown when resolving a service needs that service again. PSR-11's
// ContainerExceptionInterface has no Hack counterpart.
class CircularDependencyException extends \Exception {}
