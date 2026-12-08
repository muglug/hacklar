namespace Illuminate\Queue\Attributes;

// The number of times a job class's job may be attempted.
final class Tries implements \HH\ClassAttribute {
    public function __construct(public int $tries)[] {}
}
