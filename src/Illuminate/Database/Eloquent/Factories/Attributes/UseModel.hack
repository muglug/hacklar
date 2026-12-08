namespace Illuminate\Database\Eloquent\Factories\Attributes;

// The factory's model class, read by Factory::modelName().
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class UseModel implements \HH\ClassAttribute {
    public function __construct(public string $class)[] {}
}
