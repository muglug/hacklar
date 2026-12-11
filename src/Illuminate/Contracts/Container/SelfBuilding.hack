namespace Illuminate\Contracts\Container;

/**
 * A class that builds its own instances.
 *
 * Laravel's container sees this marker while autowiring and calls the
 * class's static newInstance() through call(). Here the container never
 * builds a class it has no factory for, so the contract names the method
 * and a registration binds it: bind<T>($c ==> T::newInstance($c)).
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's self-building contract, for applications to implement. */
interface SelfBuilding {
    public static function newInstance(
        \Illuminate\Container\Container $container,
    ): this;
}
