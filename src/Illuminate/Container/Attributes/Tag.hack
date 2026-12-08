namespace Illuminate\Container\Attributes;

use type Illuminate\Container\{Container, RewindableGenerator};

// The services tagged with a tag.
final class Tag
    implements \Illuminate\Contracts\Container\ContextualAttribute<
        RewindableGenerator<nonnull>,
    > {
    public function __construct(public string $tag) {}

    public function resolve(
        Container $container,
    ): RewindableGenerator<nonnull> {
        return $container->tagged($this->tag);
    }
}
