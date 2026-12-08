namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Vec};
use type HackCompat\View\LoopState;
use type Illuminate\Support\LazyCollection;

/**
 * Laravel's ManagesLoops. Each loop is a typed LoopState rather than an
 * array that getLastLoop() turns into a stdClass.
 */
trait ManagesLoops {
    // The stack of in-progress loops.
    protected vec<LoopState> $loopsStack = vec[];

    // Add new loop to the stack.
    public function addLoop(mixed $data): void {
        $length = null;
        if ($data is Container<_>) {
            $length = C\count($data);
        } else if ($data is \Countable && !($data is LazyCollection<_, _>)) {
            $length = $data->count();
        }

        $parent = C\last($this->loopsStack);

        $this->loopsStack[] = new LoopState(
            0,
            0,
            $length,
            $length,
            true,
            $length is nonnull ? $length === 1 : null,
            false,
            true,
            C\count($this->loopsStack) + 1,
            $parent is null ? null : clone $parent,
        );
    }

    // Increment the top loop's indices.
    public function incrementLoopIndices(): void {
        $loop = C\lastx($this->loopsStack);
        $iteration = $loop->iteration;
        $count = $loop->count;
        $remaining = $loop->remaining;

        $loop->iteration = $iteration + 1;
        $loop->index = $iteration;
        $loop->first = $iteration === 0;
        $loop->odd = !$loop->odd;
        $loop->even = !$loop->even;
        $loop->remaining =
            $count is nonnull && $remaining is nonnull ? $remaining - 1 : null;
        $loop->last = $count is nonnull ? $iteration === $count - 1 : null;
    }

    // Pop a loop from the top of the loop stack.
    public function popLoop(): void {
        $this->loopsStack =
            Vec\take($this->loopsStack, C\count($this->loopsStack) - 1);
    }

    // Get an instance of the last loop in the stack.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getLastLoop(): ?LoopState {
        return C\last($this->loopsStack);
    }

    // Get the entire loop stack.
    public function getLoopStack(): vec<LoopState> {
        return $this->loopsStack;
    }
}
