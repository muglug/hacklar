namespace Illuminate\Process;

use namespace HH\Lib\{C, Vec};

// What a sequence holds: a result or description, or output for one.
case type FakeProcessSequenceItem = string
    | vec<string>
    | ProcessResult
    | FakeProcessResult
    | FakeProcessDescription;

final class FakeProcessSequence {
    private bool $failWhenEmpty = true;
    private ?FakeProcessSequenceItem $emptyProcess = null;

    public function __construct(
        private vec<FakeProcessSequenceItem> $processes = vec[],
    ) {}

    public function push(FakeProcessSequenceItem $process): this {
        $this->processes[] = self::toProcessResult($process);
        return $this;
    }

    // Answers with the given result once the sequence is empty.
    public function whenEmpty(FakeProcessSequenceItem $process): this {
        $this->failWhenEmpty = false;
        $this->emptyProcess = self::toProcessResult($process);
        return $this;
    }

    protected static function toProcessResult(
        FakeProcessSequenceItem $process,
    ): FakeProcessSequenceItem {
        if ($process is string) return new FakeProcessResult('', 0, $process);
        if ($process is vec<_>) return new FakeProcessResult('', 0, $process);
        return $process;
    }

    public function dontFailWhenEmpty(): this {
        return $this->whenEmpty(new FakeProcessResult());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isEmpty(): bool {
        return C\is_empty($this->processes);
    }

    // The next result: Laravel's __invoke, as Hack objects are not
    // callable.
    public function invoke(): FakeProcessSequenceItem {
        if (C\is_empty($this->processes)) {
            if ($this->failWhenEmpty)
                throw new \OutOfBoundsException(
                    'A process was invoked, but the process result sequence is empty.',
                );
            return $this->emptyProcess ?? new FakeProcessResult();
        }
        $next = C\firstx($this->processes);
        $this->processes = Vec\drop($this->processes, 1);
        return $next;
    }
}
