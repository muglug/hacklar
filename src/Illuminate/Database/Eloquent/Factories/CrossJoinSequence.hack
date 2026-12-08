namespace Illuminate\Database\Eloquent\Factories;

use namespace HH\Lib\{Dict, Vec};

// Laravel's CrossJoinSequence: every combination of the given sequences'
// states, in order.
final class CrossJoinSequence extends Sequence {
    public function __construct(vec<dict<string, mixed>> ...$sequences) {
        $combinations = vec[dict[]];
        foreach ($sequences as $sequence) {
            $next = vec[];
            foreach ($combinations as $combination)
                foreach ($sequence as $state)
                    $next[] = Dict\merge($combination, $state);
            $combinations = $next;
        }
        parent::__construct(...Vec\filter($combinations, $_ ==> true));
    }
}
