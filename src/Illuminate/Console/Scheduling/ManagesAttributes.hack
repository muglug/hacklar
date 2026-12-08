namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Vec};

// A filter or reject callback: it receives the event being checked and
// may do I/O.
type ScheduledEventFilter = (function(Event): Awaitable<bool>);

// Laravel's when() and skip() take a callback or a fixed boolean.
case type ScheduledEventCondition = bool | ScheduledEventFilter;

// Laravel's environments() takes a list or the names as arguments.
case type ScheduledEventEnvironments = string | vec<string>;

/**
 * Laravel's event attributes. Filters receive the event and return an
 * awaitable, so they may query the database; Laravel resolves their
 * parameters from the container. Timezones are names; Laravel also takes
 * DateTimeZone objects. Environment enums are their string values here.
 */
trait ManagesAttributes {
    public string $expression = '* * * * *';

    // How often to repeat the event during a minute.
    public ?int $repeatSeconds = null;

    public ?string $timezone = null;

    public ?string $user = null;

    public vec<string> $environments = vec[];

    public bool $evenInMaintenanceMode = false;

    public bool $evenWhenPaused = false;

    public bool $withoutOverlapping = false;

    public bool $releaseOnTerminationSignals = true;

    public bool $onOneServer = false;

    // Minutes the overlap mutex is held.
    public int $expiresAt = 1440;

    public bool $runInBackground = false;

    protected vec<ScheduledEventFilter> $filters = vec[];

    protected vec<ScheduledEventFilter> $rejects = vec[];

    public ?string $description = null;

    public dict<arraykey, mixed> $attributes = dict[];

    public function user(string $user): this {
        $this->user = $user;
        return $this;
    }

    public function environments(
        ScheduledEventEnvironments $environments,
        string ...$more
    ): this {
        $this->environments = $environments is vec<_>
            ? $environments
            : Vec\concat(vec[$environments], $more);
        return $this;
    }

    public function evenInMaintenanceMode(): this {
        $this->evenInMaintenanceMode = true;
        return $this;
    }

    public function evenWhenPaused(): this {
        $this->evenWhenPaused = true;
        return $this;
    }

    // Events also skip while the mutex is held; see Event.
    public function withoutOverlapping(
        int $expiresAt = 1440,
        bool $releaseOnTerminationSignals = true,
    ): this {
        $this->withoutOverlapping = true;
        $this->expiresAt = $expiresAt;
        $this->releaseOnTerminationSignals = $releaseOnTerminationSignals;
        return $this;
    }

    public function onOneServer(): this {
        $this->onOneServer = true;
        return $this;
    }

    public function runInBackground(): this {
        $this->runInBackground = true;
        return $this;
    }

    public function when(ScheduledEventCondition $callback): this {
        $this->filters[] = self::conditionCallback($callback);
        return $this;
    }

    public function skip(ScheduledEventCondition $callback): this {
        $this->rejects[] = self::conditionCallback($callback);
        return $this;
    }

    private static function conditionCallback(
        ScheduledEventCondition $callback,
    ): ScheduledEventFilter {
        if ($callback is bool) return async $_ ==> $callback;
        return $callback;
    }

    public function name(string $description): this {
        return $this->description($description);
    }

    public function description(string $description): this {
        $this->description = $description;
        return $this;
    }

    // Merges the attributes as array_merge_recursive does.
    public function withAttributes(dict<arraykey, mixed> $attributes): this {
        $this->attributes =
            self::mergeRecursive($this->attributes, $attributes);
        return $this;
    }

    private static function mergeRecursive(
        dict<arraykey, mixed> $base,
        dict<arraykey, mixed> $merge,
    ): dict<arraykey, mixed> {
        $result = dict[];
        $next = 0;
        foreach ($base as $key => $value) {
            if ($key is int) {
                $result[$next] = $value;
                $next++;
            } else {
                $result[$key] = $value;
            }
        }
        foreach ($merge as $key => $value) {
            if ($key is int) {
                $result[$next] = $value;
                $next++;
                continue;
            }
            if (!C\contains_key($result, $key)) {
                $result[$key] = $value;
                continue;
            }
            $existing = $result[$key];
            $result[$key] = self::mergeRecursive(
                $existing is KeyedContainer<_, _>
                    ? self::keyed($existing)
                    : dict[0 => $existing],
                $value is KeyedContainer<_, _>
                    ? self::keyed($value)
                    : dict[0 => $value],
            );
        }
        return $result;
    }

    private static function keyed(
        KeyedContainer<arraykey, mixed> $values,
    ): dict<arraykey, mixed> {
        return dict($values);
    }
}
