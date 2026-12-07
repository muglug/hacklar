namespace Illuminate\Cache;

// Laravel's many/putMany for stores that read and write one key at a time.
trait RetrievesMultipleKeys {
    require implements \Illuminate\Contracts\Cache\Store;

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $return = dict[];
        foreach ($keys as $key) {
            $return[$key] = await $this->get($key);
        }
        return $return;
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $manyResult = null;
        foreach ($values as $key => $value) {
            $result = await $this->put($key, $value, $seconds);
            $manyResult =
                $manyResult is null ? $result : $result && $manyResult;
        }
        return $manyResult ?? false;
    }
}
