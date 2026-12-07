namespace Illuminate\Contracts\Process;

// What a run process reports. The throw callbacks receive the result and
// the exception before it is thrown.
interface ProcessResult {
    public function command(): string;

    public function successful(): bool;

    public function failed(): bool;

    public function exitCode(): ?int;

    public function output(): string;

    public function seeInOutput(string $output): bool;

    public function errorOutput(): string;

    public function seeInErrorOutput(string $output): bool;

    public function throw(
        ?(function(
            ProcessResult,
            \Illuminate\Process\Exceptions\ProcessFailedException,
        ): void) $callback = null,
    ): this;

    public function throwIf(
        bool $condition,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(
            ProcessResult,
            \Illuminate\Process\Exceptions\ProcessFailedException,
        ): void) $callback = null,
    ): this;
}
