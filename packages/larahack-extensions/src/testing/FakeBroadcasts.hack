namespace Lara\Testing;

use namespace HH\Lib\{C, Vec};
use namespace Lara;
final class FakeBroadcasts {
    private vec<\Lara\BroadcastMessage> $recorded = vec[];

    public function __construct(\Lara\EventBroadcasts $broadcasts) {
        $broadcasts->intercept($message ==> {
            $this->recorded[] = $message;
        });
    }

    public function recorded(
        ?string $event = null,
    ): vec<\Lara\BroadcastMessage> {
        return $event is null
            ? $this->recorded
            : Vec\filter(
                $this->recorded,
                $message ==> $message['event'] === $event,
            );
    }

    public function assertBroadcasted(
        string $event,
        ?(function(\Lara\BroadcastMessage): bool) $matches = null,
    ): void {
        $recorded = $this->recorded($event);
        invariant(
            $matches is null
                ? !C\is_empty($recorded)
                : C\any($recorded, $matches),
            'Expected a matching broadcast for %s',
            $event,
        );
    }

    public function assertBroadcastedTimes(string $event, int $times): void {
        invariant(
            C\count($this->recorded($event)) === $times,
            'Expected %d broadcasts for %s',
            $times,
            $event,
        );
    }

    public function assertNothingBroadcasted(): void {
        invariant(C\is_empty($this->recorded), 'Expected no broadcasts');
    }
}
