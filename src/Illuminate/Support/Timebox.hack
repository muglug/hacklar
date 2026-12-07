namespace Illuminate\Support;

// Laravel's Timebox: runs a callback and waits until a minimum duration
// has passed, so that how long a check takes does not reveal its result.
// The callback and the wait are asynchronous here, and each call works on
// a copy, so a callback's returnEarly() lasts for that call only; Laravel
// keeps the flag on the instance, which a long-lived guard serving
// concurrent requests must not share.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Tests and applications override usleep, as Laravel's tests do. */
class Timebox {
    public bool $earlyReturn = false;

    public async function call<T>(
        (function(this): Awaitable<T>) $callback,
        int $microseconds,
    ): Awaitable<T> {
        $box = clone $this;
        $start = (float)\microtime(true);
        try {
            $result = await $callback($box);
        } catch (\Exception $exception) {
            await $box->waitFrom($start, $microseconds);
            throw $exception;
        }
        await $box->waitFrom($start, $microseconds);
        return $result;
    }

    private async function waitFrom(
        float $start,
        int $microseconds,
    ): Awaitable<void> {
        $remainder = (int)(
            $microseconds - (((float)\microtime(true) - $start) * 1000000)
        );
        if (!$this->earlyReturn && $remainder > 0)
            await $this->usleep($remainder);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function returnEarly(): this {
        $this->earlyReturn = true;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function dontReturnEarly(): this {
        $this->earlyReturn = false;
        return $this;
    }

    protected async function usleep(int $microseconds): Awaitable<void> {
        await \HH\Asio\usleep($microseconds);
    }
}
