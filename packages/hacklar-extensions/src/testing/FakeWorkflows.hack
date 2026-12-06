namespace Lara\Testing;

use namespace HH\Lib\{C, Vec};
use namespace Lara;
final class FakeWorkflows {
    private vec<\Lara\WorkflowStartDispatch> $captured = vec[];

    public function __construct(
        \Lara\JobQueue $queue,
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ) {
        $queue->interceptWorkflowStarts((
            \Lara\WorkflowStartDispatch $start,
        ) ==> {
            $name = $start['name'];
            if (
                ($only is nonnull && !C\contains($only, $name)) ||
                C\contains($except, $name)
            )
                return null;
            return () ==> {
                $this->captured[] = $start;
            };
        });
    }

    public function starts(
        ?string $name = null,
    ): vec<\Lara\WorkflowStartDispatch> {
        return $name is null
            ? $this->captured
            : Vec\filter($this->captured, $start ==> $start['name'] === $name);
    }

    public function assertStarted(
        string $name,
        ?(function(\Lara\WorkflowStartDispatch): bool) $matches = null,
    ): void {
        invariant(
            $this->hasStart($name, $matches),
            'Expected a matching start for workflow %s',
            $name,
        );
    }

    public function assertStartedTimes(string $name, int $expected): void {
        $actual = C\count($this->starts($name));
        invariant(
            $actual === $expected,
            'Expected workflow %s to start %d times, observed %d',
            $name,
            $expected,
            $actual,
        );
    }

    public function assertNotStarted(
        string $name,
        ?(function(\Lara\WorkflowStartDispatch): bool) $matches = null,
    ): void {
        invariant(
            !$this->hasStart($name, $matches),
            'Unexpected matching start for workflow %s',
            $name,
        );
    }

    public function assertNothingStarted(): void {
        invariant(C\is_empty($this->captured), 'Expected no workflow starts');
    }

    private function hasStart(
        string $name,
        ?(function(\Lara\WorkflowStartDispatch): bool) $matches,
    ): bool {
        $starts = $this->starts($name);
        return
            $matches is null ? !C\is_empty($starts) : C\any($starts, $matches);
    }
}
