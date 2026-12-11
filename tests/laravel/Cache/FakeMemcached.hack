namespace Hacklar\Test\Laravel\Cache;

/**
 * A recording stand-in for HHVM's Memcached, for the ported Memcached
 * store, lock and connector tests that use PHPUnit doubles upstream: each
 * call is recorded with its arguments and returns the value set for it
 * below. It never connects to a server. The extension's methods are
 * untyped (dynamic), so each kind of result has its own typed property.
 */
final class FakeMemcached extends \Memcached {
    public vec<(string, vec<mixed>)> $calls = vec[];
    public int $resultCode = 0;
    // What get() and getWithCasToken() return; null stands for a miss.
    public ?string $value = null;
    public ?float $casToken = null;
    public ?vec<string> $values = null;
    public ?int $counter = null;
    // What the writing methods (set, add, cas, delete, ...) return.
    public bool $succeeds = true;
    public vec<dict<string, string>> $serverList = vec[];

    private function record(string $method, vec<mixed> $arguments): void {
        $this->calls[] = tuple($method, $arguments);
    }

    public function called(string $method): vec<vec<mixed>> {
        $calls = vec[];
        foreach ($this->calls as list($name, $arguments))
            if ($name === $method) $calls[] = $arguments;
        return $calls;
    }

    <<__Override>>
    public function get(mixed $key, mixed $cache_cb = null): dynamic {
        $this->record('get', vec[$key]);
        return $this->value ?? false;
    }

    <<__Override>>
    public function getWithCasToken(
        mixed $key,
        mixed $cache_cb,
        inout mixed $cas_token,
    ): dynamic {
        $this->record('getWithCasToken', vec[$key]);
        $cas_token = $this->casToken;
        return $this->value ?? false;
    }

    <<__Override>>
    public function getMulti(mixed $keys, int $flags = 0): dynamic {
        $this->record('getMulti', vec[$keys, $flags]);
        return $this->values ?? false;
    }

    <<__Override>>
    public function getResultCode(): int {
        return $this->resultCode;
    }

    <<__Override>>
    public function set(mixed $key, mixed $value, int $expiration = 0): bool {
        $this->record('set', vec[$key, $value, $expiration]);
        return $this->succeeds;
    }

    <<__Override>>
    public function setMulti(mixed $items, int $expiration = 0): bool {
        $this->record('setMulti', vec[$items, $expiration]);
        return $this->succeeds;
    }

    <<__Override>>
    public function add(mixed $key, mixed $value, int $expiration = 0): bool {
        $this->record('add', vec[$key, $value, $expiration]);
        return $this->succeeds;
    }

    <<__Override>>
    public function cas(
        float $cas_token,
        string $key,
        mixed $value,
        int $expiration = 0,
    ): bool {
        $this->record('cas', vec[$cas_token, $key, $value, $expiration]);
        return $this->succeeds;
    }

    <<__Override>>
    public function increment(string $key, int $offset = 1): dynamic {
        $this->record('increment', vec[$key, $offset]);
        return $this->counter ?? false;
    }

    <<__Override>>
    public function decrement(string $key, int $offset = 1): dynamic {
        $this->record('decrement', vec[$key, $offset]);
        return $this->counter ?? false;
    }

    <<__Override>>
    public function touch(string $key, int $expiration = 0): bool {
        $this->record('touch', vec[$key, $expiration]);
        return $this->succeeds;
    }

    <<__Override>>
    public function delete(string $key, int $time = 0): bool {
        $this->record('delete', vec[$key]);
        return $this->succeeds;
    }

    <<__Override>>
    public function flush(int $delay = 0): bool {
        $this->record('flush', vec[]);
        return $this->succeeds;
    }

    <<__Override>>
    public function addServer(string $host, int $port, int $weight = 0): bool {
        $this->record('addServer', vec[$host, $port, $weight]);
        return $this->succeeds;
    }

    <<__Override>>
    public function getServerList(): dynamic {
        $this->record('getServerList', vec[]);
        return $this->serverList;
    }

    <<__Override>>
    public function setOption(int $option, mixed $value): bool {
        $this->record('setOption', vec[$option, $value]);
        return $this->succeeds;
    }
}
