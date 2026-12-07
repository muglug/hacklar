namespace Illuminate\Log\Context;
final class Repository {
    use \Illuminate\Support\Traits\Conditionable;

    private dict<string, \Hacklar\ContextValue> $visible = dict[];
    private dict<string, \Hacklar\ContextValue> $hidden = dict[];
    private dict<string, Awaitable<mixed>> $memo = dict[];

    public function set(
        string $key,
        \Hacklar\ContextValue $value,
        bool $hidden = false,
    ): void {
        $this->forget($key);
        if ($hidden) $this->hidden[$key] = $value;
        else $this->visible[$key] = $value;
    }
    public function forget(string $key): void {
        unset($this->visible[$key]);
        unset($this->hidden[$key]);
    }
    public function get(string $key): \Hacklar\ContextValue {
        return $this->visible[$key] ?? $this->hidden[$key] ?? null;
    }
    public function fields(): dict<string, \Hacklar\ContextValue> {
        return $this->visible;
    }
    public function add(string $key, \Hacklar\ContextValue $value): this {
        $this->visible[$key] = $value;
        return $this;
    }

    public function addHidden(string $key, \Hacklar\ContextValue $value): this {
        $this->hidden[$key] = $value;
        return $this;
    }

    public function addIf(string $key, \Hacklar\ContextValue $value): this {
        if (!$this->has($key)) $this->visible[$key] = $value;
        return $this;
    }

    public function addHiddenIf(
        string $key,
        \Hacklar\ContextValue $value,
    ): this {
        if (!$this->hasHidden($key)) $this->hidden[$key] = $value;
        return $this;
    }

    public function has(string $key): bool {
        return \HH\Lib\C\contains_key($this->visible, $key);
    }

    public function missing(string $key): bool {
        return !$this->has($key);
    }

    public function hasHidden(string $key): bool {
        return \HH\Lib\C\contains_key($this->hidden, $key);
    }

    public function missingHidden(string $key): bool {
        return !$this->hasHidden($key);
    }

    public function getHidden(string $key): \Hacklar\ContextValue {
        return $this->hidden[$key] ?? null;
    }

    public function all(): dict<string, \Hacklar\ContextValue> {
        return $this->visible;
    }

    public function allHidden(): dict<string, \Hacklar\ContextValue> {
        return $this->hidden;
    }

    public function only(
        vec<string> $keys,
    ): dict<string, \Hacklar\ContextValue> {
        return \HH\Lib\Dict\select_keys($this->visible, $keys);
    }

    public function onlyHidden(
        vec<string> $keys,
    ): dict<string, \Hacklar\ContextValue> {
        return \HH\Lib\Dict\select_keys($this->hidden, $keys);
    }

    public function except(
        vec<string> $keys,
    ): dict<string, \Hacklar\ContextValue> {
        return \HH\Lib\Dict\diff_by_key(
            $this->visible,
            \HH\Lib\Dict\fill_keys($keys, true),
        );
    }

    public function exceptHidden(
        vec<string> $keys,
    ): dict<string, \Hacklar\ContextValue> {
        return \HH\Lib\Dict\diff_by_key(
            $this->hidden,
            \HH\Lib\Dict\fill_keys($keys, true),
        );
    }

    public function pull(string $key): \Hacklar\ContextValue {
        $value = $this->visible[$key] ?? null;
        unset($this->visible[$key]);
        return $value;
    }

    public function pullHidden(string $key): \Hacklar\ContextValue {
        $value = $this->hidden[$key] ?? null;
        unset($this->hidden[$key]);
        return $value;
    }

    public function forgetHidden(string $key): this {
        unset($this->hidden[$key]);
        return $this;
    }

    public function increment(string $key, int $amount = 1): this {
        $current = $this->visible[$key] ?? 0;
        invariant(
            $current is int,
            'Only integer context values can be incremented',
        );
        $this->visible[$key] = $current + $amount;
        return $this;
    }

    public function decrement(string $key, int $amount = 1): this {
        return $this->increment($key, -$amount);
    }

    public function remember(
        string $key,
        (function(): \Hacklar\ContextValue) $callback,
    ): \Hacklar\ContextValue {
        if ($this->has($key)) return $this->visible[$key];
        $value = $callback();
        $this->visible[$key] = $value;
        return $value;
    }

    public function rememberHidden(
        string $key,
        (function(): \Hacklar\ContextValue) $callback,
    ): \Hacklar\ContextValue {
        if ($this->hasHidden($key)) return $this->hidden[$key];
        $value = $callback();
        $this->hidden[$key] = $value;
        return $value;
    }

    public function isEmpty(): bool {
        return \HH\Lib\C\is_empty($this->visible) &&
            \HH\Lib\C\is_empty($this->hidden);
    }

    public function flush(): this {
        $this->visible = dict[];
        $this->hidden = dict[];
        return $this;
    }

    // Runs $callback with extra context, then restores the previous values.
    public function scope<T>(
        (function(): T) $callback,
        dict<string, \Hacklar\ContextValue> $data = dict[],
        dict<string, \Hacklar\ContextValue> $hidden = dict[],
    ): T {
        $visible = $this->visible;
        $hiddenBefore = $this->hidden;
        foreach ($data as $key => $value)
            $this->visible[$key] = $value;
        foreach ($hidden as $key => $value)
            $this->hidden[$key] = $value;
        try {
            return $callback();
        } finally {
            $this->visible = $visible;
            $this->hidden = $hiddenBefore;
        }
    }

    public async function once<<<__Enforceable>> reify T>(
        string $key,
        (function(): Awaitable<T>) $compute,
    ): Awaitable<T> {
        if (!\HH\Lib\C\contains_key($this->memo, $key)) {
            $this->memo[$key] = async {
                await \HH\RescheduleWaitHandle::create(
                    \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
                    0,
                );
                return await $compute();
            };
        }
        return (await $this->memo[$key]) as T;
    }

    public function encode(string $payload): string {
        return \json_encode(
            vec[$this->visible, $this->hidden, \base64_encode($payload)],
        ) as string;
    }
    private static function parts(string $envelope): vec<mixed> {
        return \json_decode($envelope, true, 512, \JSON_FB_HACK_ARRAYS)
            as vec<_>;
    }
    public static function decode(
        string $envelope,
    ): (\Illuminate\Log\Context\Repository, string) {
        $parts = self::parts($envelope);
        invariant(\HH\Lib\C\count($parts) === 3, 'Invalid contextual job');
        $context = new \Illuminate\Log\Context\Repository();
        foreach (vec[false, true] as $i => $hidden) {
            $fields = $parts[$i] as dict<_, _>;
            foreach ($fields as $k => $v) {
                invariant(
                    $k is string &&
                        ($v is null || $v is string || $v is num || $v is bool),
                    'Invalid job context field',
                );
                $context->set($k, $v, $hidden);
            }
        }
        return tuple(
            $context,
            \base64_decode($parts[2] as string, true) as string,
        );
    }
}
