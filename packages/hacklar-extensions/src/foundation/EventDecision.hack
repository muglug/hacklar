namespace Hacklar;

final class EventDecision {
    private function __construct(private bool $vetoed) {}

    public static function allow(): EventDecision {
        return new EventDecision(false);
    }

    public static function veto(): EventDecision {
        return new EventDecision(true);
    }

    public function isVeto(): bool {
        return $this->vetoed;
    }
}
