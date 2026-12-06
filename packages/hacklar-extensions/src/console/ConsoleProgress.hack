namespace Hacklar;

use namespace HH\Lib\{Math, Str};
final class ConsoleProgress {
    private int $completed = 0;
    private int $tick = 0;
    private bool $finished = false;

    public function __construct(
        private ?int $total,
        private string $label,
        private (function(): Awaitable<void>) $refresh,
        private (function(string): Awaitable<void>) $finish,
    ) {
        invariant($total is null || $total >= 0, 'Invalid progress total');
    }

    public function label(string $message): Awaitable<void> {
        invariant(!$this->finished, 'Progress has ended');
        $this->label = $message;
        return ($this->refresh)();
    }

    public function advance(int $amount): Awaitable<void> {
        invariant(!$this->finished && $amount >= 0, 'Invalid progress advance');
        $total = $this->total;
        if ($total is null) $this->tick = ($this->tick + 1) % 4;
        else $this->completed += Math\minva($amount, $total - $this->completed);
        return ($this->refresh)();
    }

    public function frame(): string {
        $total = $this->total;
        if ($total is null)
            return vec['|', '/', '-', '\\'][$this->tick].' '.$this->label;
        $width = 16;
        $filled =
            $total === 0 ? $width : (int)($width * ($this->completed / $total));
        return '['.
            Str\repeat('=', $filled).
            Str\repeat(' ', $width - $filled).
            '] '.
            (string)$this->completed.
            '/'.
            (string)$total.
            ' '.
            $this->label;
    }

    public function finish(string $message): Awaitable<void> {
        invariant(!$this->finished, 'Progress has ended');
        $this->finished = true;
        return ($this->finish)($message);
    }
}
