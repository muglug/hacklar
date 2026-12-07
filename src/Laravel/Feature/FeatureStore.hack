namespace Laravel\Feature;

interface FeatureStore {
    public function read(string $global, string $id): Awaitable<?string>;
    public function write(
        string $id,
        string $json,
        bool $active,
        bool $replace,
    ): Awaitable<void>;
    public function forget(string $id): Awaitable<void>;
}
