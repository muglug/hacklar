namespace Illuminate\Contracts\Container;

/**
 * Laravel's when()->needs()->give() builder.
 *
 * needs() takes the service type as a type argument, so it returns a
 * builder typed for that service and give() takes a factory returning it.
 * giveTagged() and giveConfig() are left out: here a contextual binding
 * keys a class-typed service, and a tagged list or a config value is not
 * one. A consumer's factory reads $container->tagged() or the config
 * directly instead.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contextual binding contract. */
interface ContextualBindingBuilder<TService> {
    public function needs<reify T as nonnull>(): ContextualBindingBuilder<T>;

    public function give(
        (function(\Illuminate\Container\Container): TService) $implementation,
    ): this;
}
