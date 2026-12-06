namespace Illuminate\Database\Eloquent\Attributes;

use type Lara\ModelScopeProvider;

final class ScopedBy implements \HH\ClassAttribute {
    public vec<class<ModelScopeProvider>> $classes;

    public function __construct(
        class<ModelScopeProvider> ...$classes
    )[write_props] {
        $this->classes = $classes;
    }
}
