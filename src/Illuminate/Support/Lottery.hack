namespace Illuminate\Support;

use namespace HH\Lib\SecureRandom;
final class Lottery {
    public function __construct(private ?(function(int): int) $pick = null) {}
    public function wins(int $chances, int $outOf): bool {
        invariant(
            $outOf > 0 && $chances >= 0 && $chances <= $outOf,
            'Invalid lottery odds',
        );
        if ($chances === 0 || $chances === $outOf) return $chances === $outOf;
        $pick = $this->pick;
        $n = $pick is null ? SecureRandom\int(1, $outOf) : $pick($outOf);
        invariant($n >= 1 && $n <= $outOf, 'Lottery draw outside range');
        return $n <= $chances;
    }
}
