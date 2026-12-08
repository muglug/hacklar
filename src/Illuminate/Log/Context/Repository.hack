namespace Illuminate\Log\Context;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Log\Context\Events\{ContextDehydrating, ContextHydrated};

// A context event: Laravel's ContextDehydrating or ContextHydrated.
case type ContextEvent = ContextDehydrating | ContextHydrated;

// Laravel's dehydrated context: each value serialized, by key.
type DehydratedContext = shape(
    'data' => dict<string, string>,
    'hidden' => dict<string, string>,
);

// Called with the error, key, serialized value and whether it was hidden
// when a value cannot be restored; returns the value to use instead.
type UnserializeExceptionHandler = (function(
    \Throwable,
    string,
    string,
    bool,
): \Hacklar\ContextValue);

/**
 * Laravel's Illuminate\Log\Context\Repository. Values are scalars
 * (Hacklar\ContextValue), so dehydrate() serializes them with json_encode
 * rather than PHP's serialize, and a stack is
 * dehydrated as a JSON list and hydrated back into a stack. The events
 * dispatcher is optional: without one the repository keeps its own.
 * dehydrate() and hydrate() are async because the dispatcher is. Left out:
 * Macroable (__call). It uses SerializesModels as upstream does; context
 * values are scalars, so no model is ever swapped for an identifier.
 */
final class Repository {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Queue\SerializesModels;

    private static ?UnserializeExceptionHandler
        $handleUnserializeExceptionsUsing = null;
    private Dispatcher<ContextEvent> $events;

    public function __construct(?Dispatcher<ContextEvent> $events = null) {
        $this->events = $events ?? new Dispatcher<ContextEvent>();
    }

    // Execute the given callback when context is about to be dehydrated.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dehydrating((function(this): void) $callback): this {
        $this->events->listen(async $event ==> {
            if ($event is ContextDehydrating) $callback($event->context);
        });
        return $this;
    }

    // Execute the given callback when context has been hydrated.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function hydrated((function(this): void) $callback): this {
        $this->events->listen(async $event ==> {
            if ($event is ContextHydrated) $callback($event->context);
        });
        return $this;
    }

    // Handle unserialize exceptions using the given callback.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function handleUnserializeExceptionsUsing(
        ?UnserializeExceptionHandler $callback,
    ): this {
        self::$handleUnserializeExceptionsUsing = $callback;
        return $this;
    }

    // Dehydrate the context data: null when there is none.
    public async function dehydrate(): Awaitable<?DehydratedContext> {
        $instance = new Repository($this->events);
        $instance->visible = $this->visible;
        $instance->hidden = $this->hidden;
        $instance->stacks = $this->stacks;
        $instance->hiddenStacks = $this->hiddenStacks;
        await $instance->events->dispatch(new ContextDehydrating($instance));
        if ($instance->isEmpty()) return null;
        $serialize = (mixed $value) ==> \json_encode($value) as string;
        return shape(
            'data' => \HH\Lib\Dict\merge(
                \HH\Lib\Dict\map($instance->visible, $serialize),
                \HH\Lib\Dict\map($instance->stacks, $serialize),
            ),
            'hidden' => \HH\Lib\Dict\merge(
                \HH\Lib\Dict\map($instance->hidden, $serialize),
                \HH\Lib\Dict\map($instance->hiddenStacks, $serialize),
            ),
        );
    }

    // Hydrate the context instance, replacing what it holds.
    public async function hydrate(
        ?DehydratedContext $context,
    ): Awaitable<this> {
        $this->flush();
        foreach (vec[false, true] as $hidden) {
            $values = $context is null
                ? dict[]
                : ($hidden ? $context['hidden'] : $context['data']);
            foreach ($values as $key => $serialized) {
                try {
                    $value = \json_decode(
                        $serialized,
                        true,
                        512,
                        \JSON_FB_HACK_ARRAYS,
                    );
                    if ($value is vec<_>) {
                        $stack = vec[];
                        foreach ($value as $item)
                            $stack[] = self::scalar($item);
                        if ($hidden) $this->hiddenStacks[$key] = $stack;
                        else $this->stacks[$key] = $stack;
                        continue;
                    }
                    if ($value is null && $serialized !== 'null')
                        throw new \RuntimeException(
                            'Unable to unserialize context value ['.$key.'].',
                        );
                    $value = self::scalar($value);
                } catch (\Throwable $e) {
                    $handler = self::$handleUnserializeExceptionsUsing;
                    if ($handler is null) throw $e;
                    $value = $handler($e, $key, $serialized, $hidden);
                }
                if ($hidden) $this->hidden[$key] = $value;
                else $this->visible[$key] = $value;
            }
        }
        await $this->events->dispatch(new ContextHydrated($this));
        return $this;
    }

    private static function scalar(mixed $value): \Hacklar\ContextValue {
        if (
            $value is null ||
            $value is string ||
            $value is int ||
            $value is float ||
            $value is bool
        ) return $value;
        throw new \RuntimeException('Context values must be scalars.');
    }

    private dict<string, \Hacklar\ContextValue> $visible = dict[];
    private dict<string, \Hacklar\ContextValue> $hidden = dict[];
    private dict<string, Awaitable<mixed>> $memo = dict[];
    // Laravel keeps stacks as list values in the same bag. Context values
    // are scalars here, so stacks live beside the scalar fields and a key
    // holds either one value or one stack.
    private dict<string, vec<\Hacklar\ContextValue>> $stacks = dict[];
    private dict<string, vec<\Hacklar\ContextValue>> $hiddenStacks = dict[];

    public function set(
        string $key,
        \Hacklar\ContextValue $value,
        bool $hidden = false,
    ): void {
        $this->forget($key);
        if ($hidden) $this->hidden[$key] = $value;
        else $this->visible[$key] = $value;
    }
    public function forget(string $key): this {
        unset($this->visible[$key]);
        unset($this->hidden[$key]);
        unset($this->stacks[$key]);
        unset($this->hiddenStacks[$key]);
        return $this;
    }
    public function get(string $key): \Hacklar\ContextValue {
        return $this->visible[$key] ?? null;
    }
    public function fields(): dict<string, \Hacklar\ContextValue> {
        return $this->visible;
    }
    public function add(string $key, \Hacklar\ContextValue $value): this {
        unset($this->stacks[$key]);
        $this->visible[$key] = $value;
        return $this;
    }

    public function addHidden(string $key, \Hacklar\ContextValue $value): this {
        unset($this->hiddenStacks[$key]);
        $this->hidden[$key] = $value;
        return $this;
    }

    public function addIf(string $key, \Hacklar\ContextValue $value): this {
        if (!$this->has($key)) $this->add($key, $value);
        return $this;
    }

    public function addHiddenIf(
        string $key,
        \Hacklar\ContextValue $value,
    ): this {
        if (!$this->hasHidden($key)) $this->addHidden($key, $value);
        return $this;
    }

    public function has(string $key): bool {
        return \HH\Lib\C\contains_key($this->visible, $key) ||
            \HH\Lib\C\contains_key($this->stacks, $key);
    }

    public function missing(string $key): bool {
        return !$this->has($key);
    }

    public function hasHidden(string $key): bool {
        return \HH\Lib\C\contains_key($this->hidden, $key) ||
            \HH\Lib\C\contains_key($this->hiddenStacks, $key);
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
        unset($this->hiddenStacks[$key]);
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

    public function push(string $key, \Hacklar\ContextValue ...$values): this {
        if (!$this->isStackable($key))
            throw new \RuntimeException(
                'Unable to push value onto context stack for key ['.$key.'].',
            );
        $stack = $this->stacks[$key] ?? vec[];
        foreach ($values as $value)
            $stack[] = $value;
        $this->stacks[$key] = $stack;
        return $this;
    }

    public function pop(string $key): \Hacklar\ContextValue {
        $stack = $this->stacks[$key] ?? vec[];
        if (\HH\Lib\C\is_empty($stack))
            throw new \RuntimeException(
                'Unable to pop value from context stack for key ['.$key.'].',
            );
        $value = \HH\Lib\C\lastx($stack);
        $this->stacks[$key] =
            \HH\Lib\Vec\slice($stack, 0, \HH\Lib\C\count($stack) - 1);
        return $value;
    }

    public function pushHidden(
        string $key,
        \Hacklar\ContextValue ...$values
    ): this {
        if (!$this->isHiddenStackable($key))
            throw new \RuntimeException(
                'Unable to push value onto hidden context stack for key ['.
                $key.
                '].',
            );
        $stack = $this->hiddenStacks[$key] ?? vec[];
        foreach ($values as $value)
            $stack[] = $value;
        $this->hiddenStacks[$key] = $stack;
        return $this;
    }

    public function popHidden(string $key): \Hacklar\ContextValue {
        $stack = $this->hiddenStacks[$key] ?? vec[];
        if (\HH\Lib\C\is_empty($stack))
            throw new \RuntimeException(
                'Unable to pop value from hidden context stack for key ['.
                $key.
                '].',
            );
        $value = \HH\Lib\C\lastx($stack);
        $this->hiddenStacks[$key] =
            \HH\Lib\Vec\slice($stack, 0, \HH\Lib\C\count($stack) - 1);
        return $value;
    }

    public function getStack(string $key): vec<\Hacklar\ContextValue> {
        return $this->stacks[$key] ?? vec[];
    }

    public function getHiddenStack(string $key): vec<\Hacklar\ContextValue> {
        return $this->hiddenStacks[$key] ?? vec[];
    }

    public function allStacks(): dict<string, vec<\Hacklar\ContextValue>> {
        return $this->stacks;
    }

    public function stackContains(
        string $key,
        \Hacklar\ContextValue $value,
        bool $strict = false,
    ): bool {
        return self::contains($this->stacks[$key] ?? vec[], $value, $strict);
    }

    public function hiddenStackContains(
        string $key,
        \Hacklar\ContextValue $value,
        bool $strict = false,
    ): bool {
        return
            self::contains($this->hiddenStacks[$key] ?? vec[], $value, $strict);
    }

    private static function contains(
        vec<\Hacklar\ContextValue> $stack,
        \Hacklar\ContextValue $value,
        bool $strict,
    ): bool {
        foreach ($stack as $item) {
            if ($strict ? $item === $value : self::looselyEquals($item, $value))
                return true;
        }
        return false;
    }

    // PHP's loose ==, under which numeric strings equal their numbers.
    private static function looselyEquals(
        \Hacklar\ContextValue $left,
        \Hacklar\ContextValue $right,
    ): bool {
        if (
            ($left is num || \is_numeric($left)) &&
            ($right is num || \is_numeric($right))
        ) return (float)$left === (float)$right;
        return $left == $right;
    }

    protected function isStackable(string $key): bool {
        return !\HH\Lib\C\contains_key($this->visible, $key);
    }

    protected function isHiddenStackable(string $key): bool {
        return !\HH\Lib\C\contains_key($this->hidden, $key);
    }

    public function isEmpty(): bool {
        return \HH\Lib\C\is_empty($this->visible) &&
            \HH\Lib\C\is_empty($this->hidden) &&
            \HH\Lib\C\is_empty($this->stacks) &&
            \HH\Lib\C\is_empty($this->hiddenStacks);
    }

    public function flush(): this {
        $this->visible = dict[];
        $this->hidden = dict[];
        $this->stacks = dict[];
        $this->hiddenStacks = dict[];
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
