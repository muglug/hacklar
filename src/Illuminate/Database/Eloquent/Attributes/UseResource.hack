namespace Illuminate\Database\Eloquent\Attributes;

// The model's JSON resource. Laravel names the class with a string; the
// typed class lets toResource() call the resource's make() without
// constructing a class from its name.
final class UseResource implements \HH\ClassAttribute {
    public function __construct(
        public class<\Illuminate\Http\Resources\Json\JsonResource> $class,
    )[] {}
}
