namespace Illuminate\Process;

use namespace HH\Lib\Str;
use type Illuminate\Process\Exceptions\ProcessFailedException;

/**
 * The result of a real process. Laravel reads it from the Symfony process;
 * here InvokedProcess builds it from the command line, exit code and the
 * output it collected. Quiet processes collect no output.
 */
final class ProcessResult
    implements \Illuminate\Contracts\Process\ProcessResult {
    public function __construct(
        private string $command,
        private ?int $exitCode,
        private string $output,
        private string $errorOutput,
    ) {}

    public function command(): string {
        return $this->command;
    }

    public function successful(): bool {
        return $this->exitCode === 0;
    }

    public function failed(): bool {
        return !$this->successful();
    }

    public function exitCode(): ?int {
        return $this->exitCode;
    }

    public function output(): string {
        return $this->output;
    }

    public function seeInOutput(string $output): bool {
        return Str\contains($this->output(), $output);
    }

    public function errorOutput(): string {
        return $this->errorOutput;
    }

    public function seeInErrorOutput(string $output): bool {
        return Str\contains($this->errorOutput(), $output);
    }

    public function throw(
        ?(function(
            \Illuminate\Contracts\Process\ProcessResult,
            ProcessFailedException,
        ): void) $callback = null,
    ): this {
        if ($this->successful()) return $this;
        $exception = new ProcessFailedException($this);
        if ($callback is nonnull) $callback($this, $exception);
        throw $exception;
    }

    public function throwIf(
        bool $condition,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(
            \Illuminate\Contracts\Process\ProcessResult,
            ProcessFailedException,
        ): void) $callback = null,
    ): this {
        return $condition ? $this->throw($callback) : $this;
    }
}
