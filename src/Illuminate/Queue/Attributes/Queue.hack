namespace Illuminate\Queue\Attributes;

/**
 * The queue a job class's jobs are sent to. A Hack enum declared as string
 * is passed as its value where Laravel calls enum_value.
 */
final class Queue implements \HH\ClassAttribute {
    public function __construct(public string $queue)[] {}
}
