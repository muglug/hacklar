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
