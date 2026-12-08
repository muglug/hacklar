namespace Illuminate\Support\Testing\Fakes;

use type Illuminate\Bus\Chainable;

/**
 * Laravel's pending chain for BusFake: dispatch() hands the first job,
 * carrying the chain, to the fake, which records it. Jobs are bus
 * commands or batches, as for PendingChain.
 */
final class PendingChainFake extends \Illuminate\Foundation\Bus\PendingChain {
    public function __construct(
        BusFake $bus,
        ?Chainable $job,
        vec<Chainable> $chain,
    ) {
        parent::__construct($job, $chain, $bus);
    }
}
