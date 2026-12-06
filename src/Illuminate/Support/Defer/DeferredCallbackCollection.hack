namespace Illuminate\Support\Defer;
// Owned by a request or CLI operation. Keys coalesce duplicate refreshes.
final class DeferredCallbackCollection {
    private dict<arraykey, (function(): Awaitable<void>)> $work = dict[];
    public function push((function(): Awaitable<void>) $work): void {
        $this->work[\HH\Lib\C\count($this->work)] = $work;
    }
    public function once(
        string $name,
        (function(): Awaitable<void>) $work,
    ): void {
        if (!\HH\Lib\C\contains_key($this->work, $name))
            $this->work[$name] = $work;
    }
    public async function run(): Awaitable<void> {
        $pending = $this->work;
        $this->work = dict[];
        foreach ($pending as $work) {
            try {
                await $work();
            } catch (\Throwable $error) {
                \error_log('Deferred callback failed: '.\get_class($error));
            }
        }
    }
}
