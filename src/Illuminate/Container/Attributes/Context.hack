namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Log\Context\Repository;

// A context value (or a hidden one), from the container's context
// repository. The repository has no default argument, so a missing key
// gives the default here.
final class Context
    implements \Illuminate\Contracts\Container\ContextualAttribute<mixed> {
    public function __construct(
        public string $key,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public mixed $default = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public bool $hidden = false,
    ) {}

    public function resolve(Container $container): mixed {
        $repository = $container->make<Repository>();
        if ($this->hidden) {
            return $repository->hasHidden($this->key)
                ? $repository->getHidden($this->key)
                : $this->default;
        }
        return $repository->has($this->key)
            ? $repository->get($this->key)
            : $this->default;
    }
}
