namespace Illuminate\Contracts\Process;

/**
 * A process started in the background. Output callbacks receive the
 * stream ('out' or 'err') and the chunk, as Symfony's do. Waiting is
 * asynchronous, because the real process is drained by an HHVM async
 * monitor, so wait, waitUntil and stop return awaitables. Laravel leaves
 * stop and ensureNotTimedOut off the contract and returns a union of the
 * real and fake classes from start(); Hack has no union return, so start()
 * returns this contract and the contract carries both.
 */
interface InvokedProcess {
    public function id(): ?int;

    public function command(): string;

    public function signal(int $signal): this;

    public function running(): bool;

    public function output(): string;

    public function errorOutput(): string;

    public function latestOutput(): string;

    public function latestErrorOutput(): string;

    public function ensureNotTimedOut(): void;

    public function wait(
        ?(function(string, string): void) $output = null,
    ): Awaitable<ProcessResult>;

    public function waitUntil(
        ?(function(string, string): bool) $output = null,
    ): Awaitable<ProcessResult>;

    // Stops the process, sending SIGTERM and then $signal (SIGKILL by
    // default) after $timeout seconds, and returns its exit code.
    public function stop(
        float $timeout = 10.0,
        ?int $signal = null,
    ): Awaitable<?int>;
}
