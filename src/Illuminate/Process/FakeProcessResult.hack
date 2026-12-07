namespace Illuminate\Process;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Process\Exceptions\ProcessFailedException;

// Laravel's array|string output: a string, or a list of lines.
case type ProcessOutput = string | vec<string>;

final class FakeProcessResult
    implements \Illuminate\Contracts\Process\ProcessResult {
    private string $output;
    private string $errorOutput;

    public function __construct(
        private string $command = '',
        private int $exitCode = 0,
        ProcessOutput $output = '',
        ProcessOutput $errorOutput = '',
    ) {
        $this->output = self::normalizeOutput($output);
        $this->errorOutput = self::normalizeOutput($errorOutput);
    }

    // Ends a string with one newline. Lines are each ended with a newline
    // and the last one trimmed, as in Laravel; withCommand normalizes the
    // joined string again, which restores it.
    protected static function normalizeOutput(ProcessOutput $output): string {
        if ($output is string) {
            // PHP's empty() treats '0' as empty too.
            if ($output === '' || $output === '0') return '';
            return Str\trim_right($output, "\n")."\n";
        }
        if ($output === vec[]) return '';
        return Str\trim_right(
            Str\join(
                Vec\map($output, $line ==> Str\trim_right($line, "\n")."\n"),
                '',
            ),
            "\n",
        );
    }

    public function command(): string {
        return $this->command;
    }

    public function withCommand(string $command): FakeProcessResult {
        return new FakeProcessResult(
            $command,
            $this->exitCode,
            $this->output,
            $this->errorOutput,
        );
    }

    public function successful(): bool {
        return $this->exitCode === 0;
    }

    public function failed(): bool {
        return !$this->successful();
    }

    public function exitCode(): int {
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
