namespace Illuminate\Contracts\Container;

// Thrown when the container cannot resolve a service. PSR-11's
// ContainerExceptionInterface has no Hack counterpart, so this extends
// \Exception alone.
class BindingResolutionException extends \Exception {}
