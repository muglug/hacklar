namespace Illuminate\Support\Testing\Fakes;

use namespace Hacklar;
final class EventFake<T> extends \Illuminate\Events\Dispatcher<T> {
    private vec<T> $recorded = vec[];
    public function __construct(
        private ?(function(T): bool) $intercept = null,
    ) {}
    <<__Override>>
    public async function dispatchResponses(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<vec<mixed>> {
        if ($this->record($event)) return vec[];
        return await parent::dispatchResponses($event, $tx);
    }
    <<__Override>>
    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        if ($this->record($event)) return null;
        return await parent::until($event, $tx);
    }
    <<__Override>>
    public async function dispatchSafely(
        T $event,
        (function(\Throwable): void) $report,
    ): Awaitable<void> {
        if (!$this->record($event))
            await parent::dispatchSafely($event, $report);
    }
    private function record(T $event): bool {
        $when = $this->intercept;
        if ($when is nonnull && !$when($event)) return false;
        $this->recorded[] = $event;
        return true;
    }
    public function recorded(): vec<T> {
        return $this->recorded;
    }
}
