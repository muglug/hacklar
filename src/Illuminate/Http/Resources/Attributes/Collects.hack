namespace Illuminate\Http\Resources\Attributes;

// Names the resource a resource collection collects.
final class Collects implements \HH\ClassAttribute {
    public function __construct(
        public class<\Illuminate\Http\Resources\Json\JsonResource> $class,
    ) {}
}
