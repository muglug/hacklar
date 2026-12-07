namespace Illuminate\Container;

use type Illuminate\Container\Container as ServiceContainer;

final class ContextualBindingBuilder<TService> {
    public function __construct(
        private ServiceContainer $container,
        private classname<nonnull> $consumer,
        private ?(function(
            (function(ServiceContainer): TService),
        ): void) $register = null,
    ) {}

    public function needs<reify T as nonnull>(): ContextualBindingBuilder<T> {
        return new ContextualBindingBuilder<T>(
            $this->container,
            $this->consumer,
            ((function(ServiceContainer): T) $factory) ==> $this->container
                ->addContextualBinding<T>($this->consumer, $factory),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Contextual bindings can be registered fluently. */
    public function give((function(ServiceContainer): TService) $implementation): this {
        $register = $this->register;
        invariant($register is nonnull, 'Specify the contextual service first');
        $register($implementation);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Contextual bindings can be registered fluently. */
    public function giveService<<<__Enforceable>> reify T as nonnull>(): this
    where
        T as TService {
        return $this->give($services ==> $services->get<T>());
    }
}
