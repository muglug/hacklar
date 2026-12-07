namespace Illuminate\Process;

use namespace HH\Lib\{C, Str, Vec};

// One described chunk of output: 'out' or 'err', and the line.
type FakeProcessOutput = shape('type' => string, 'buffer' => string);

/**
 * Describes a fake process's lifecycle: its pid, output in order, exit
 * code and how many times running() reports it still running. Laravel's
 * toSymfonyProcess is not ported, as there is no Symfony process.
 */
final class FakeProcessDescription {
    public int $processId = 1000;
    public vec<FakeProcessOutput> $output = vec[];
    public int $exitCode = 0;
    public int $runIterations = 0;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function id(int $processId): this {
        $this->processId = $processId;
        return $this;
    }

    public function output(ProcessOutput $output): this {
        return $this->describe('out', $output);
    }

    public function errorOutput(ProcessOutput $output): this {
        return $this->describe('err', $output);
    }

    private function describe(string $type, ProcessOutput $output): this {
        if ($output is string) {
            $this->output[] = shape(
                'type' => $type,
                'buffer' => Str\trim_right($output, "\n")."\n",
            );
            return $this;
        }
        foreach ($output as $line)
            $this->describe($type, $line);
        return $this;
    }

    // Replaces all of the standard output with the string.
    public function replaceOutput(string $output): this {
        return $this->replace('out', $output);
    }

    public function replaceErrorOutput(string $output): this {
        return $this->replace('err', $output);
    }

    private function replace(string $type, string $output): this {
        $this->output =
            Vec\filter($this->output, $chunk ==> $chunk['type'] !== $type);
        if ($output !== '')
            $this->output[] = shape(
                'type' => $type,
                'buffer' => Str\trim_right($output, "\n")."\n",
            );
        return $this;
    }

    public function exitCode(int $exitCode): this {
        $this->exitCode = $exitCode;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function iterations(int $iterations): this {
        return $this->runsFor($iterations);
    }

    public function runsFor(int $iterations): this {
        $this->runIterations = $iterations;
        return $this;
    }

    public function toProcessResult(string $command): FakeProcessResult {
        return new FakeProcessResult(
            $command,
            $this->exitCode,
            $this->resolveOutput(),
            $this->resolveErrorOutput(),
        );
    }

    protected function resolveOutput(): string {
        return $this->resolve('out');
    }

    protected function resolveErrorOutput(): string {
        return $this->resolve('err');
    }

    private function resolve(string $type): string {
        $output =
            Vec\filter($this->output, $chunk ==> $chunk['type'] === $type);
        return C\is_empty($output)
            ? ''
            : Str\trim_right(
                Str\join(Vec\map($output, $chunk ==> $chunk['buffer']), ''),
                "\n",
            ).
            "\n";
    }
}
