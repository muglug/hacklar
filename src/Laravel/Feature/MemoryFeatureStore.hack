namespace Laravel\Feature;

use namespace HH\Lib\C;
final class MemoryFeatureStore implements \Laravel\Feature\FeatureStore {
    private dict<string, string> $values = dict[];
    public async function read(string $global, string $id): Awaitable<?string> {
        return $this->values[$id] ?? $this->values[$global] ?? null;
    }
    public async function write(
        string $id,
        string $json,
        bool $_active,
        bool $replace,
    ): Awaitable<void> {
        if ($replace || !C\contains_key($this->values, $id))
            $this->values[$id] = $json;
    }
    public async function forget(string $id): Awaitable<void> {
        unset($this->values[$id]);
    }
}
