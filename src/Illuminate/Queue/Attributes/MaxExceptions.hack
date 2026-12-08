namespace Illuminate\Queue\Attributes;

// The number of unhandled exceptions a job class's job may throw.
final class MaxExceptions implements \HH\ClassAttribute {
    public function __construct(public int $maxExceptions)[] {}
}
