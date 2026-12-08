namespace Illuminate\Console\Scheduling;

use type Illuminate\Contracts\Bus\Command as BusCommand;

/**
 * Laravel's pending attributes for the next event or a group of events,
 * started from a Schedule attribute method (Schedule::daily()->...).
 * Laravel records the deferred event methods through __call and forwards
 * the schedule methods there; here each deferred method is declared and
 * recorded as a closure replayed on the event, and call, command, job,
 * exec and group forward explicitly. Event macros are not ported.
 */
final class PendingEventAttributes {
    use ManagesFrequencies;

    const vec<string> DEFERRED_EVENT_METHODS = vec[
        'before',
        'after',
        'then',
        'thenWithOutput',
        'onSuccess',
        'onSuccessWithOutput',
        'onFailure',
        'onFailureWithOutput',
        'pingBefore',
        'pingBeforeIf',
        'thenPing',
        'thenPingIf',
        'pingOnSuccess',
        'pingOnSuccessIf',
        'pingOnFailure',
        'pingOnFailureIf',
        'sendOutputTo',
        'appendOutputTo',
    ];

    // The recorded deferred method calls to replay on each event.
    protected vec<(function(Event): void)> $macros = vec[];

    public function __construct(protected Schedule $schedule) {}

    public function currentTime(): \DateTimeImmutable {
        return $this->schedule->currentTime();
    }

    public function mergeAttributes(Event $event): void {
        $event->expression = $this->expression;
        $event->repeatSeconds = $this->repeatSeconds;
        $description = $this->description;
        if ($description is nonnull) $event->name($description);
        if ($this->attributes !== dict[])
            $event->attributes = $this->attributes;
        $timezone = $this->timezone;
        if ($timezone is nonnull) $event->timezone($timezone);
        if ($this->user is nonnull) $event->user = $this->user;
        if ($this->environments !== vec[])
            $event->environments($this->environments);
        if ($this->evenInMaintenanceMode) $event->evenInMaintenanceMode();
        if ($this->evenWhenPaused) $event->evenWhenPaused();
        if ($this->withoutOverlapping)
            $event->withoutOverlapping(
                $this->expiresAt,
                $this->releaseOnTerminationSignals,
            );
        if ($this->onOneServer) $event->onOneServer();
        if ($this->runInBackground) $event->runInBackground();
        foreach ($this->filters as $filter)
            $event->when($filter);
        foreach ($this->rejects as $reject)
            $event->skip($reject);
        foreach ($this->macros as $macro)
            $macro($event);
    }

    private function defer((function(Event): void) $method): this {
        $this->macros[] = $method;
        return $this;
    }

    public function before(ScheduledEventCallback $callback): this {
        return $this->defer($event ==> {
            $event->before($callback);
        });
    }

    public function after(ScheduledEventCallback $callback): this {
        return $this->defer($event ==> {
            $event->after($callback);
        });
    }

    public function then(ScheduledEventCallback $callback): this {
        return $this->defer($event ==> {
            $event->then($callback);
        });
    }

    public function thenWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        return $this->defer($event ==> {
            $event->thenWithOutput($callback, $onlyIfOutputExists);
        });
    }

    public function onSuccess(ScheduledEventCallback $callback): this {
        return $this->defer($event ==> {
            $event->onSuccess($callback);
        });
    }

    public function onSuccessWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        return $this->defer($event ==> {
            $event->onSuccessWithOutput($callback, $onlyIfOutputExists);
        });
    }

    public function onFailure(ScheduledEventCallback $callback): this {
        return $this->defer($event ==> {
            $event->onFailure($callback);
        });
    }

    public function onFailureWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        return $this->defer($event ==> {
            $event->onFailureWithOutput($callback, $onlyIfOutputExists);
        });
    }

    public function pingBefore(string $url): this {
        return $this->defer($event ==> {
            $event->pingBefore($url);
        });
    }

    public function pingBeforeIf(bool $value, string $url): this {
        return $this->defer($event ==> {
            $event->pingBeforeIf($value, $url);
        });
    }

    public function thenPing(string $url): this {
        return $this->defer($event ==> {
            $event->thenPing($url);
        });
    }

    public function thenPingIf(bool $value, string $url): this {
        return $this->defer($event ==> {
            $event->thenPingIf($value, $url);
        });
    }

    public function pingOnSuccess(string $url): this {
        return $this->defer($event ==> {
            $event->pingOnSuccess($url);
        });
    }

    public function pingOnSuccessIf(bool $value, string $url): this {
        return $this->defer($event ==> {
            $event->pingOnSuccessIf($value, $url);
        });
    }

    public function pingOnFailure(string $url): this {
        return $this->defer($event ==> {
            $event->pingOnFailure($url);
        });
    }

    public function pingOnFailureIf(bool $value, string $url): this {
        return $this->defer($event ==> {
            $event->pingOnFailureIf($value, $url);
        });
    }

    public function sendOutputTo(string $location, bool $append = false): this {
        return $this->defer($event ==> {
            $event->sendOutputTo($location, $append);
        });
    }

    public function appendOutputTo(string $location): this {
        return $this->defer($event ==> {
            $event->appendOutputTo($location);
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel forwards schedule methods from pending attributes. */
    public function call(
        (function(): Awaitable<mixed>) $callback,
    ): CallbackEvent {
        return $this->schedule->call($callback);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel forwards schedule methods from pending attributes. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel forwards schedule methods from pending attributes. */
    public function command(
        string $command,
        CommandParameters $parameters = dict[],
    ): Event {
        return $this->schedule->command($command, $parameters);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel forwards schedule methods from pending attributes. */
    public function job(
        BusCommand<mixed> $job,
        ?string $queue = null,
        ?string $connection = null,
    ): CallbackEvent {
        return $this->schedule->job($job, $queue, $connection);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel forwards schedule methods from pending attributes. */
    public function exec(
        string $command,
        CommandParameters $parameters = dict[],
    ): Event {
        return $this->schedule->exec($command, $parameters);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel forwards schedule methods from pending attributes. */
    public function group((function(Schedule): void) $events): void {
        $this->schedule->group($events);
    }
}
