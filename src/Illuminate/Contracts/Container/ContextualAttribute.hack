namespace Illuminate\Contracts\Container;

/**
 * An attribute that resolves a value from the container.
 *
 * Laravel's interface is a marker and each attribute has a static
 * resolve(self $attribute, Container $container) that the container
 * finds by name while reflecting on a constructor parameter. Hack cannot
 * call a static method found by name without magic, and the container
 * does not reflect on parameters, so here the attribute resolves itself
 * through this typed instance method. A factory calls it directly, or
 * through Container::resolveFromAttribute() to honour whenHasAttribute().
 */
interface ContextualAttribute<+T> extends \HH\ParameterAttribute {
    public function resolve(\Illuminate\Container\Container $container): T;
}
