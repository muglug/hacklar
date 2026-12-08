namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;

// What the container resolves for a class, with parameter overrides. The
// class comes from an attribute argument, not a type argument, so the
// value is nonnull rather than an instance of the class.
final class Give
    implements \Illuminate\Contracts\Container\ContextualAttribute<nonnull> {
    public function __construct(
        public classname<nonnull> $class,
        public dict<string, mixed> $params = dict[],
    ) {}

    public function resolve(Container $container): nonnull {
        return $container->makeClass($this->class, $this->params);
    }
}
