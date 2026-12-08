namespace Illuminate\Testing\Console;

use namespace HH\Lib\{C, IO, Str, Vec};

/**
 * Laravel's FakeBufferedOutput: records each message written and checks
 * it against the expected output. Symfony's BufferedOutput is a write
 * handle here; each write is one message, without its trailing newline,
 * as Symfony passes writeln's message to doWrite.
 */
final class FakeBufferedOutput implements IO\WriteHandle {
    protected vec<string> $written = vec[];
    protected string $buffer = '';
    protected ?(int, string) $latest = null;
    protected ?(string, string) $outOfOrder = null;
    // The expected lines not yet printed, keyed by their position.
    protected dict<int, string> $expected;

    public function __construct(
        vec<string> $expected = vec[],
        protected vec<string> $expectedSubstrings = vec[],
        protected vec<string> $unexpected = vec[],
        protected vec<string> $unexpectedSubstrings = vec[],
        protected ?bool $expectsOutput = null,
    ) {
        $this->expected = dict($expected);
    }

    // Record the given message against the expected output.
    protected function doWrite(string $message): void {
        $this->written[] = $message;
        $i = C\find_key($this->expected, $line ==> $line === $message);
        if ($i is nonnull) {
            unset($this->expected[$i]);
            $latest = $this->latest;
            if ($latest is nonnull && $i < $latest[0]) {
                $this->outOfOrder ??= tuple($latest[1], $message);
            } else {
                $this->latest = tuple($i, $message);
            }
        }
        $this->expectedSubstrings = Vec\filter(
            $this->expectedSubstrings,
            $text ==> !Str\contains($message, $text),
        );
    }

    // The message for the first unmet output expectation.
    public function failure(): ?string {
        if (!C\is_empty($this->expected))
            return 'Output "'.C\firstx($this->expected).'" was not printed.';
        $outOfOrder = $this->outOfOrder;
        if ($outOfOrder is nonnull)
            return 'Output "'.
                $outOfOrder[0].
                '" was printed before "'.
                $outOfOrder[1].
                '".';
        if (!C\is_empty($this->expectedSubstrings))
            return 'Output does not contain "'.
                C\firstx($this->expectedSubstrings).
                '".';
        if ($this->expectsOutput === true && C\is_empty($this->written))
            return 'No output was printed.';
        if ($this->expectsOutput === false && !C\is_empty($this->written))
            return 'Output "'.$this->written[0].'" was printed.';
        foreach ($this->unexpected as $line) {
            if (C\contains($this->written, $line))
                return 'Output "'.$line.'" was printed.';
        }
        foreach ($this->unexpectedSubstrings as $text) {
            foreach ($this->written as $message) {
                if (Str\contains($message, $text))
                    return 'Output "'.$text.'" was printed.';
            }
        }
        return null;
    }

    // Everything written, as BufferedOutput::fetch() returns it.
    public function fetch(): string {
        $content = $this->buffer;
        $this->buffer = '';
        return $content;
    }

    protected function writeImpl(string $bytes): int {
        $this->buffer .= $bytes;
        $this->doWrite(Str\strip_suffix($bytes, "\n"));
        return Str\length($bytes);
    }

    public async function writeAllowPartialSuccessAsync(
        string $bytes,
        ?int $_timeout_ns = null,
    ): Awaitable<int> {
        return $this->writeImpl($bytes);
    }

    public async function writeAllAsync(
        string $bytes,
        ?int $_timeout_ns = null,
    ): Awaitable<void> {
        $this->writeImpl($bytes);
    }
}
