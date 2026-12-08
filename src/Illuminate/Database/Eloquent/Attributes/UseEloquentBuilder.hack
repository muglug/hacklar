namespace Illuminate\Database\Eloquent\Attributes;

// The class is named as a string, as in Laravel. bin/models emits typed
// code for the class named in a model's schema options; at runtime the
// attribute is only read, never used to construct the class.
final class UseEloquentBuilder implements \HH\ClassAttribute {
    public function __construct(public string $builderClass)[] {}
}
