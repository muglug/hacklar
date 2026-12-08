namespace Illuminate\Support\Testing\Fakes;

use type Illuminate\Bus\PendingBatch;

/**
 * Laravel's truth test for a batch in an asserted chain
 * (BusFake::chainedBatch()). Hack has no __invoke, so the test is run with
 * test().
 */
final class ChainedBatchTruthTest {
    public function __construct(
        protected (function(PendingBatch): bool) $callback,
    ) {}

    public function test(PendingBatch $pendingBatch): bool {
        return ($this->callback)($pendingBatch);
    }
}
