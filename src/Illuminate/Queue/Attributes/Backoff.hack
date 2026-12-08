namespace Illuminate\Queue\Attributes;

/**
 * The seconds to wait before each retry of a job class's job. Laravel
 * keeps one delay as an int and several as an array; here the delays are
 * always a vec.
 */
final class Backoff implements \HH\ClassAttribute {
    // The delays, in seconds.
    public vec<int> $backoff;

    public function __construct(int ...$backoff)[write_props] {
        $this->backoff = vec($backoff);
    }
}
