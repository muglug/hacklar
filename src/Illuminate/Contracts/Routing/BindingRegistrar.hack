namespace Illuminate\Contracts\Routing;

use type Illuminate\Routing\RouteBinder;

// Laravel's BindingRegistrar; a binder is a closure, not a 'Class@method'
// string.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface BindingRegistrar {
    // Add a new route parameter binder.
    public function bind(string $key, RouteBinder $binder): void;

    // Get the binding callback for a given binding.
    public function getBindingCallback(string $key): ?RouteBinder;
}
