namespace Illuminate\Queue\Attributes;

// The number of seconds a job class's job may run.
final class Timeout implements \HH\ClassAttribute {
    public function __construct(public int $timeout)[] {}
}
