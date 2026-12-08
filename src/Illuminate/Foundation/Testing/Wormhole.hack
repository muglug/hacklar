namespace Illuminate\Foundation\Testing;

use type Hacklar\Clock;

// A Wormhole callback: called after travelling, before travelling back.
type WormholeCallback = (function(): mixed);

/**
 * Laravel's Wormhole over the application's Hacklar\Clock, where Laravel
 * sets Carbon's test time. The clock is passed in, as there is no global
 * Carbon test time; back() takes it too.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class Wormhole {
    public function __construct(public int $value, protected Clock $clock) {}

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function microsecond(?WormholeCallback $callback = null): mixed {
        return $this->microseconds($callback);
    }

    public function microseconds(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' microseconds');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function millisecond(?WormholeCallback $callback = null): mixed {
        return $this->milliseconds($callback);
    }

    public function milliseconds(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)($this->value * 1000).' microseconds');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function second(?WormholeCallback $callback = null): mixed {
        return $this->seconds($callback);
    }

    public function seconds(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' seconds');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function minute(?WormholeCallback $callback = null): mixed {
        return $this->minutes($callback);
    }

    public function minutes(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' minutes');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hour(?WormholeCallback $callback = null): mixed {
        return $this->hours($callback);
    }

    public function hours(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' hours');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function day(?WormholeCallback $callback = null): mixed {
        return $this->days($callback);
    }

    public function days(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' days');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function week(?WormholeCallback $callback = null): mixed {
        return $this->weeks($callback);
    }

    public function weeks(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' weeks');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function month(?WormholeCallback $callback = null): mixed {
        return $this->months($callback);
    }

    public function months(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' months');
        return $this->handleCallback($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function year(?WormholeCallback $callback = null): mixed {
        return $this->years($callback);
    }

    public function years(?WormholeCallback $callback = null): mixed {
        $this->travel('+'.(string)$this->value.' years');
        return $this->handleCallback($callback);
    }

    // Travel back to the current time.
    public static function back(Clock $clock): \DateTimeImmutable {
        $clock->setTestNow();
        return $clock->preciseNow();
    }

    private function travel(string $modifier): void {
        $this->clock->setTestNow($this->clock->preciseNow()->modify($modifier));
    }

    // Run the callback, if any, and travel back afterwards.
    protected function handleCallback(?WormholeCallback $callback): mixed {
        if ($callback is null) return null;
        try {
            return $callback();
        } finally {
            $this->clock->setTestNow();
        }
    }
}
