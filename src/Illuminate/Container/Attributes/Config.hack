namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Config\Repository;

// A configuration value, from the container's config repository.
final class Config
    implements \Illuminate\Contracts\Container\ContextualAttribute<mixed> {
    public function __construct(
        public string $key,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public mixed $default = null,
    ) {}

    public function resolve(Container $container): mixed {
        return $container->make<Repository>()->get($this->key, $this->default);
    }
}
