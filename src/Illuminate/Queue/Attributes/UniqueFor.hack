namespace Illuminate\Queue\Attributes;

// The number of seconds a unique job class's lock is held.
final class UniqueFor implements \HH\ClassAttribute {
    public function __construct(public int $uniqueFor)[] {}
}
