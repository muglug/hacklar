namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Dict, Vec};
use namespace Hacklar;
final class QueueFake implements Fake {
    use \Illuminate\Support\InteractsWithTime;
    private vec<\Hacklar\QueueDispatch> $captured = vec[];

    public function __construct(
        private \Hacklar\JobQueue $queue,
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ) {
        $matches = (string $name) ==> (
            $only is null || C\contains($only, $name)
        ) &&
            !C\contains($except, $name);
        $queue->intercept((\Hacklar\QueueDispatch $job) ==> {
            if (!$matches($job['name'])) return null;
            return () ==> {
                $this->captured[] = $job;
            };
        });
    }

    // Hack-only: lets the queue run jobs again, as when Laravel's
    // Queue::fakeFor() restores the manager.
    public function stopIntercepting(): void {
        $this->queue->stopIntercepting();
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

    // The captured jobs with this name that pass the optional filter.
    public function pushed(
        string $job,
        ?(function(\Hacklar\QueueDispatch): bool) $callback = null,
    ): vec<\Hacklar\QueueDispatch> {
        $jobs = $this->jobs($job);
        return $callback is null ? $jobs : Vec\filter($jobs, $callback);
    }

    public function hasPushed(string $job): bool {
        return !C\is_empty($this->jobs($job));
    }

    public function pushedJobs(): dict<string, vec<\Hacklar\QueueDispatch>> {
        return Dict\group_by($this->captured, $job ==> $job['name']);
    }

    public function size(?string $queue = null): int {
        return C\count(
            $queue is null
                ? $this->captured
                : Vec\filter(
                    $this->captured,
                    $job ==> $job['queue'] === $queue,
                ),
        );
    }

    public function assertPushedTimes(string $job, int $times = 1): void {
        $this->assertPushed($job, $times);
    }

    public function assertPushedOnce(string $job): void {
        $this->assertPushed($job, 1);
    }

    public function assertPushedOn(
        string $queue,
        string $job,
        ?(function(\Hacklar\QueueDispatch): bool) $callback = null,
    ): void {
        invariant(
            C\any(
                $this->pushed($job, $callback),
                $pushed ==> $pushed['queue'] === $queue,
            ),
            'Expected %s to be dispatched on the %s queue',
            $job,
            $queue,
        );
    }

    public function assertNotPushed(
        string $job,
        ?(function(\Hacklar\QueueDispatch): bool) $callback = null,
    ): void {
        invariant(
            C\is_empty($this->pushed($job, $callback)),
            'Unexpected %s job was dispatched',
            $job,
        );
    }

    public function assertCount(int $expectedCount): void {
        invariant(
            C\count($this->captured) === $expectedCount,
            'Expected %d jobs to be dispatched, observed %d',
            $expectedCount,
            C\count($this->captured),
        );
    }

    public function assertPushedWithChain(
        string $name,
        vec<string> $chain,
    ): void {
        $this->assertChained($name, $chain);
    }

    public function assertPushedWithoutChain(string $job): void {
        invariant(
            C\any(
                $this->jobs($job),
                $pushed ==> C\is_empty($pushed['chain'] ?? vec[]),
            ),
            'Expected %s to be dispatched without a chain',
            $job,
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
}
