namespace Illuminate\Contracts\Config;

// A configuration key, or a list of keys (with defaults) to read or set.
case type ConfigKeys = arraykey | vec<arraykey> | dict<arraykey, mixed>;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's configuration contract. */
interface Repository {
    public function has(ConfigKeys $key): bool;
    public function get(ConfigKeys $key, mixed $default = null): mixed;
    public function all(): dict<arraykey, mixed>;
    public function set(ConfigKeys $key, mixed $value = null): void;
    public function prepend(arraykey $key, mixed $value): void;
    public function push(arraykey $key, mixed $value): void;
}
