namespace Illuminate\Foundation\Testing\Concerns;

use type Hacklar\Clock;
use type Illuminate\Foundation\Testing\Wormhole;

// A callback that runs while the clock is at the travelled-to time.
type TimeTravelCallback = (function(\DateTimeImmutable): mixed);

/**
 * Laravel's time travel helpers over the application's Hacklar\Clock,
 * where Laravel sets Carbon's test time. A clock is bound when the
 * application has none. The callbacks take the time travelled to.
 */
trait InteractsWithTime {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    // Freeze time; with a callback, run it and travel back afterwards.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function freezeTime(?TimeTravelCallback $callback = null): mixed {
        $now = $this->clock()->preciseNow();
        $result = $this->travelTo($now, $callback);
        return $callback is null ? $now : $result;
    }

    // Freeze time at the beginning of the current second.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function freezeSecond(?TimeTravelCallback $callback = null): mixed {
        $now = $this->clock()->now();
        $result = $this->travelTo($now, $callback);
        return $callback is null ? $now : $result;
    }

    // Begin travelling to another time.
    public function travel(int $value): Wormhole {
        return new Wormhole($value, $this->clock());
    }

    // Travel to another time; with a callback, run it and travel back.
    public function travelTo(
        \DateTimeInterface $date,
        ?TimeTravelCallback $callback = null,
    ): mixed {
        $clock = $this->clock();
        $clock->setTestNow($date);
        if ($callback is null) return null;
        try {
            return $callback($clock->preciseNow());
        } finally {
            $clock->setTestNow();
        }
    }

    // Travel back to the current time.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function travelBack(): \DateTimeImmutable {
        return Wormhole::back($this->clock());
    }

    // The application's clock, bound when the application has none.
    protected function clock(): Clock {
        if (!$this->app()->bound<Clock>())
            $this->app()->instance<Clock>(new Clock());
        return $this->app()->get<Clock>();
    }
}
