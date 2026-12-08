namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Filesystem\Filesystem;
use type Illuminate\Filesystem\FilesystemManager;

// The named disk, from the container's filesystem manager.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Storage
    implements \Illuminate\Contracts\Container\ContextualAttribute<Filesystem> {
    public function __construct(public ?string $disk = null) {}

    public function resolve(Container $container): Filesystem {
        return $container->make<FilesystemManager>()->disk($this->disk);
    }
}
