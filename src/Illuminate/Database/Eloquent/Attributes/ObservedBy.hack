namespace Illuminate\Database\Eloquent\Attributes;

use type Hacklar\ModelObserverProvider;

final class ObservedBy implements \HH\ClassAttribute {
    public vec<class<ModelObserverProvider>> $classes;

    public function __construct(
        class<ModelObserverProvider> ...$classes
    )[write_props] {
        $this->classes = $classes;
    }
}
