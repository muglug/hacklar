namespace Illuminate\Queue\Attributes;

// The number of seconds before a job class's job is available.
final class Delay implements \HH\ClassAttribute {
    public function __construct(public int $delay)[] {}
}
