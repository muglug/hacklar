namespace Laravel\Feature;

use namespace HH\Lib\{C, Vec};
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

final class SqlFeatureStore implements \Laravel\Feature\FeatureStore {
    public function __construct(private \Hacklar\Executor $db) {}
    public async function read(string $global, string $id): Awaitable<?string> {
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT enabled,contents FROM lara_features WHERE ',
            )
                ->then(\Hacklar\Sql::inList('id', vec[$global, $id]))
                ->then(\Hacklar\Sql::raw(' ORDER BY CASE WHEN id = '))
                ->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' THEN 0 ELSE 1 END LIMIT 1')),
        );
        $row = $result['rows'][0] ?? null;
        return $row is null ? null : self::contents($row);
    }

    public async function readExact(
        vec<string> $ids,
    ): Awaitable<dict<string, string>> {
        if (C\is_empty($ids)) return dict[];
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT id,enabled,contents FROM lara_features WHERE ',
            )
                ->then(\Hacklar\Sql::inList('id', $ids)),
        );
        $stored = dict[];
        foreach ($result['rows'] as $row)
            $stored[($row['id'] ?? null) as string] = self::contents($row);
        return $stored;
    }

    private static function contents(\Hacklar\RawRow $row): string {
        $json = $row['contents'] ?? null;
        return $json is string
            ? $json
            : (
                \Hacklar\Value::integer($row['enabled'] ?? null) === 1
                    ? 'true'
                    : 'false'
            );
    }
    public async function write(
        string $id,
        string $json,
        bool $active,
        bool $replace,
    ): Awaitable<void> {
        $fields = dict['contents' => $json, 'enabled' => (int)$active];
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_features',
            vec[\HH\Lib\Dict\merge(dict['id' => $id], $fields)],
            $replace ? $fields : dict['id' => $id],
        );
    }
    public async function forget(string $id): Awaitable<void> {
        await $this->db->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_features WHERE id = ')->then(
                \Hacklar\Sql::value($id),
            ),
        );
    }
}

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

type FeatureHook = (function(?string): ?shape('value' => mixed));

final class FeatureFlags {
    private \Laravel\Feature\FeatureStore $store;
    private dict<string, (function(?string): Awaitable<mixed>)> $resolve =
        dict[];
    private dict<string, \Laravel\Feature\FeatureHook> $before = dict[];
    public function __construct(
        ?\Hacklar\Executor $db,
        ?\Laravel\Feature\FeatureStore $store = null,
    ) {
        $this->store =
            $store ?? new \Laravel\Feature\SqlFeatureStore($db as nonnull);
    }
    public static function storageKey(string $name, ?string $scope): string {
        return \hash('sha256', \json_encode(vec[$name, $scope]) as string)
            as string;
    }
    public function define(
        string $name,
        (function(?string): Awaitable<mixed>) $resolve,
        ?\Laravel\Feature\FeatureHook $before = null,
    ): void {
        invariant(!C\contains_key($this->resolve, $name), 'Duplicate feature');
        $this->resolve[$name] = $resolve;
        if ($before is nonnull) $this->before[$name] = $before;
    }
    public function names(): vec<string> {
        return Vec\keys($this->resolve);
    }

    private static function active(mixed $value): bool {
        if (
            $value is null ||
            $value === false ||
            $value === '' ||
            $value === 0 ||
            $value === 0.0
        ) return false;
        if ($value is vec<_> || $value is dict<_, _>)
            return !C\is_empty($value);
        return true;
    }
    private static function encode(mixed $value): string {
        $error = null;
        $json = \json_encode_with_error($value, inout $error);
        invariant($error is null, 'Feature value must be JSON encodable');
        return $json as string;
    }
    public async function set(
        string $name,
        bool $enabled,
        ?string $scope = null,
    ): Awaitable<void> {
        await $this->put($name, $enabled, $scope);
    }
    public async function put(
        string $name,
        mixed $value,
        ?string $scope = null,
    ): Awaitable<void> {
        await $this->store->write(
            self::storageKey($name, $scope),
            self::encode($value),
            self::active($value),
            true,
        );
    }
    public async function forget(
        string $name,
        ?string $scope = null,
    ): Awaitable<void> {
        await $this->store->forget(self::storageKey($name, $scope));
    }
    public async function value(
        string $name,
        ?string $scope = null,
    ): Awaitable<mixed> {
        $before = $this->before[$name] ?? null;
        if ($before is nonnull) {
            $forced = $before($scope);
            if ($forced is nonnull) return $forced['value'];
        }
        $id = self::storageKey($name, $scope);
        $global = self::storageKey($name, null);
        $stored = await $this->store->read($global, $id);
        if ($stored is null) {
            $resolve = $this->resolve[$name] ?? null;
            if ($resolve is null) return false;
            $value = await $resolve($scope);
            await $this->store
                ->write($id, self::encode($value), self::active($value), false);
            $stored = await $this->store->read($global, $id);
            if ($stored is null) return false;
        }
        return \json_decode($stored, true, 512, \JSON_FB_HACK_ARRAYS);
    }
    public async function enabled(
        string $name,
        ?string $scope = null,
    ): Awaitable<bool> {
        return self::active(await $this->value($name, $scope));
    }
}
