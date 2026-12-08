namespace Illuminate\Database\Eloquent\Attributes;

// The model's resource collection. Laravel names the class with a string;
// the typed class lets it be made without constructing a class from its
// name.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class UseResourceCollection implements \HH\ClassAttribute {
    public function __construct(
        public class<\Illuminate\Http\Resources\Json\ResourceCollection> $class,
    )[] {}
}
