namespace Illuminate\Database\Eloquent\Factories;

use namespace HH\Lib\{C, Vec};
use type HackCompat\Database\EloquentModel;

type SequenceState = (function(
    Sequence,
    dict<string, mixed>,
    ?EloquentModel,
): dict<string, mixed>);

/**
 * Laravel's factory Sequence: each call returns the next state in turn.
 * Laravel's items are arrays or closures; here the constructor takes
 * attribute arrays and fromCallbacks() takes typed callbacks, which receive
 * the sequence, the attributes so far and the parent model. Hack has no
 * callable objects and __invoke() cannot be called directly, so the factory
 * calls next().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] CrossJoinSequence extends it, as in Laravel. */
class Sequence implements \Countable {
    protected vec<SequenceState> $sequence;
    public int $count;
    public int $index = 0;

    public function __construct(dict<string, mixed> ...$sequence) {
        $this->sequence =
            Vec\map($sequence, $state ==> ($_, $_, $_) ==> $state);
        $this->count = C\count($sequence);
    }

    public static function fromCallbacks(SequenceState ...$sequence): Sequence {
        $instance = new Sequence();
        $instance->sequence = vec($sequence);
        $instance->count = C\count($sequence);
        return $instance;
    }

    public function count(): int {
        return $this->count;
    }

    public function next(
        dict<string, mixed> $attributes = dict[],
        ?EloquentModel $parent = null,
    ): dict<string, mixed> {
        invariant($this->count > 0, 'A sequence needs at least one state');
        $state = $this->sequence[$this->index % $this->count];
        try {
            return $state($this, $attributes, $parent);
        } finally {
            $this->index++;
        }
    }
}
