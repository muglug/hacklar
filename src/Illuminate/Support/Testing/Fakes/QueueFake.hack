namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Vec};
use namespace Lara;
final class QueueFake {
    private vec<\Lara\QueueDispatch> $captured = vec[];
    private vec<\Lara\QueueGroupDispatch> $batches = vec[];
    private vec<\Lara\QueuePlanDispatch> $plans = vec[];

    public function __construct(
        \Lara\JobQueue $queue,
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ) {
        $matches = (string $name) ==> (
            $only is null || C\contains($only, $name)
        ) &&
            !C\contains($except, $name);
        $queue->intercept(
            (\Lara\QueueDispatch $job) ==> {
                if (!$matches($job['name'])) return null;
                return () ==> {
                    $this->captured[] = $job;
                };
            },
            (\Lara\QueueGroupDispatch $group) ==> {
                if ($group['mode'] === \Lara\JobGroupMode::BATCH)
                    return () ==> {
                        $this->batches[] = $group;
                    };
                $head = C\firstx($group['entries']);
                if (!$matches($head['name'])) return null;
                return () ==> {
                    $this->captured[] = shape(
                        'id' => $group['id'],
                        'name' => $head['name'],
                        'payload' => $head['payload'],
                        'available_at' => $group['available_at'],
                        'delay' => $group['delay'],
                        'connection' => $group['connection'],
                        'queue' => $group['queue'],
                        'chain' => Vec\drop($group['entries'], 1),
                        'group_options' => $group['options'],
                        'on_complete' => $group['on_complete'],
                    );
                };
            },
            (\Lara\QueuePlanDispatch $dispatch) ==> {
                $plan = $dispatch['plan'];
                if ($plan->mode === \Lara\JobGroupMode::CHAIN) {
                    $head = C\first($plan->steps);
                    $job = $head['job'] ?? null;
                    if ($job is nonnull && !$matches($job['name'])) return null;
                }
                return () ==> {
                    $this->plans[] = $dispatch;
                };
            },
        );
    }

    public function jobs(?string $name = null): vec<\Lara\QueueDispatch> {
        return $name is null
            ? $this->captured
            : Vec\filter($this->captured, $job ==> $job['name'] === $name);
    }

    public function assertPushed(string $name, int $expected = 1): void {
        $observed = C\count($this->jobs($name));
        invariant(
            $observed === $expected,
            'Expected %s to be dispatched %d times, observed %d',
            $name,
            $expected,
            $observed,
        );
    }

    public function assertNothingPushed(): void {
        invariant(C\is_empty($this->captured), 'Expected no dispatched jobs');
    }

    public function assertChained(string $head, vec<string> $tail): void {
        foreach ($this->jobs($head) as $job) {
            $chain = $job['chain'] ?? null;
            if (
                $chain is nonnull &&
                Vec\map($chain, $entry ==> $entry['name']) === $tail
            )
                return;
        }
        invariant_violation(
            'No dispatched chain starts with %s and follows the expected order',
            $head,
        );
    }

    public function batches(): vec<\Lara\QueueGroupDispatch> {
        return $this->batches;
    }

    public function plans(): vec<\Lara\QueuePlanDispatch> {
        return $this->plans;
    }

    public function assertBatchCount(int $expected): void {
        invariant(
            C\count($this->batches) === $expected,
            'Expected %d batches, observed %d',
            $expected,
            C\count($this->batches),
        );
    }
}
