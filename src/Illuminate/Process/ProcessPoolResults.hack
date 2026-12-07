namespace Illuminate\Process;

use namespace HH\Lib\C;

final class ProcessPoolResults {
    public function __construct(
        private dict<arraykey, \Hacklar\ProcessResult> $results,
    ) {}

    public function successful(): bool {
        return C\every(
            $this->results,
            $result ==> $result['code'] === 0 && !$result['timed_out'],
        );
    }

    public function failed(): bool {
        return !$this->successful();
    }

    public function collect(
    ): \Illuminate\Support\Collection<arraykey, \Hacklar\ProcessResult> {
        return new \Illuminate\Support\Collection($this->results);
    }

    public function offsetExists(arraykey $offset): bool {
        return C\contains_key($this->results, $offset);
    }

    public function offsetGet(arraykey $offset): ?\Hacklar\ProcessResult {
        return $this->results[$offset] ?? null;
    }

    public function offsetSet(
        arraykey $offset,
        \Hacklar\ProcessResult $value,
    ): void {
        $this->results[$offset] = $value;
    }

    public function offsetUnset(arraykey $offset): void {
        unset($this->results[$offset]);
    }

    public function getIterator(
    ): \HH\KeyedIterator<arraykey, \Hacklar\ProcessResult> {
        foreach ($this->results as $key => $result)
            yield $key => $result;
    }
}
