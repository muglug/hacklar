namespace Illuminate\Support\Defer;

use namespace HH\Lib\{C, Dict, Keyset};

type DeferredWork = (function(): Awaitable<void>);

// Owned by a request or CLI operation. Keys coalesce duplicate refreshes:
// named callbacks are keyed by name, others by insertion number.
final class DeferredCallbackCollection implements \Countable {
    private dict<arraykey, DeferredWork> $work = dict[];
    private int $next = 0;

    public function push(DeferredWork $work): void {
        $this->work[$this->next] = $work;
        $this->next++;
    }

    public function once(string $name, DeferredWork $work): void {
        if (!C\contains_key($this->work, $name)) $this->work[$name] = $work;
    }

    public function run(): Awaitable<void> {
        return $this->invokeWhen();
    }

    public function first(): ?DeferredWork {
        return C\first($this->work);
    }

    public function invoke(): Awaitable<void> {
        return $this->invokeWhen();
    }

    // Runs and removes the callbacks the filter accepts (all by default),
    // logging failures so one callback cannot stop the rest.
    public async function invokeWhen(
        ?(function(arraykey, DeferredWork): bool) $when = null,
    ): Awaitable<void> {
        $pending = $this->forgetDuplicates()->work;
        $run = $when is null
            ? $pending
            : Dict\filter_with_key(
                $pending,
                ($key, $work) ==> $when($key, $work),
            );
        $remaining =
            Dict\filter_keys($pending, $key ==> !C\contains_key($run, $key));
        $this->work = $remaining;
        foreach ($run as $work) {
            try {
                await $work();
            } catch (\Throwable $error) {
                \error_log('Deferred callback failed: '.\get_class($error));
            }
        }
        // Callbacks deferred by the ones that just ran are invoked too, as
        // Laravel does.
        if (
            C\any(
                Keyset\keys($this->work),
                $key ==> !C\contains_key($remaining, $key),
            )
        )
            await $this->invokeWhen($when);
    }

    public function forget(string $name): void {
        unset($this->work[$name]);
    }

    // Named callbacks are already unique by key, so nothing is removed.
    protected function forgetDuplicates(): this {
        return $this;
    }

    public function offsetExists(arraykey $offset): bool {
        return C\contains_key($this->work, $offset);
    }

    public function offsetGet(arraykey $offset): ?DeferredWork {
        return $this->work[$offset] ?? null;
    }

    // A null offset appends, like push.
    public function offsetSet(?arraykey $offset, DeferredWork $value): void {
        if ($offset is null) {
            $this->push($value);
        } else {
            $this->work[$offset] = $value;
        }
    }

    public function offsetUnset(arraykey $offset): void {
        unset($this->work[$offset]);
    }

    public function count(): int {
        return C\count($this->work);
    }
}
