namespace Illuminate\Process;

use namespace HH\Lib\C;

// Laravel's ArrayAccess is written out as the offset methods, which Hack
// does not call for $results[$key].
final class ProcessPoolResults
    implements \IteratorAggregate<\Illuminate\Contracts\Process\ProcessResult> {
    public function __construct(
        private dict<arraykey, \Illuminate\Contracts\Process\ProcessResult>
            $results,
    ) {}

    public function successful(): bool {
        return C\every($this->results, $result ==> $result->successful());
    }

    public function failed(): bool {
        return !$this->successful();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function collect(): \Illuminate\Support\Collection<
        arraykey,
        \Illuminate\Contracts\Process\ProcessResult,
    > {
        return new \Illuminate\Support\Collection($this->results);
    }

    public function offsetExists(arraykey $offset): bool {
        return C\contains_key($this->results, $offset);
    }

    public function offsetGet(
        arraykey $offset,
    ): \Illuminate\Contracts\Process\ProcessResult {
        return $this->results[$offset];
    }

    public function offsetSet(
        arraykey $offset,
        \Illuminate\Contracts\Process\ProcessResult $value,
    ): void {
        $this->results[$offset] = $value;
    }

    public function offsetUnset(arraykey $offset): void {
        unset($this->results[$offset]);
    }

    public function getIterator(): \HH\KeyedIterator<
        arraykey,
        \Illuminate\Contracts\Process\ProcessResult,
    > {
        foreach ($this->results as $key => $result)
            yield $key => $result;
    }
}
