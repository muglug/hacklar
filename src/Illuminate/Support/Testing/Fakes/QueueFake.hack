namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Vec};
use namespace Hacklar;
final class QueueFake {
    private vec<\Hacklar\QueueDispatch> $captured = vec[];
    private vec<\Hacklar\QueueGroupDispatch> $batches = vec[];
    private vec<\Hacklar\QueuePlanDispatch> $plans = vec[];

    public function __construct(
        \Hacklar\JobQueue $queue,
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ) {
        $matches = (string $name) ==> (
            $only is null || C\contains($only, $name)
        ) &&
            !C\contains($except, $name);
        $queue->intercept(
            (\Hacklar\QueueDispatch $job) ==> {
                if (!$matches($job['name'])) return null;
                return () ==> {
                    $this->captured[] = $job;
                };
            },
            (\Hacklar\QueueGroupDispatch $group) ==> {
                if ($group['mode'] === \Hacklar\JobGroupMode::BATCH)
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
            (\Hacklar\QueuePlanDispatch $dispatch) ==> {
                $plan = $dispatch['plan'];
                if ($plan->mode === \Hacklar\JobGroupMode::CHAIN) {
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

    public function jobs(?string $name = null): vec<\Hacklar\QueueDispatch> {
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

    public function batches(): vec<\Hacklar\QueueGroupDispatch> {
        return $this->batches;
    }

    public function plans(): vec<\Hacklar\QueuePlanDispatch> {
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
