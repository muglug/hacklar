namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Hacklar\OptionType;
use type HackCompat\Cron\CronExpression;

/**
 * Laravel's schedule:list command. --environment takes one environment
 * (Laravel's option repeats). Expressions are rewritten into the display
 * timezone by CronExpressionTimezoneConverter, as in Laravel.
 * Relative due dates are rendered in Carbon's diffForHumans style, and
 * the terminal width comes from $COLUMNS (80 by default) unless a
 * resolver is set. Output colour tags are not written.
 */
final class ScheduleListCommand extends \Illuminate\Console\Command {
    protected static ?(function(): int) $terminalWidthResolver = null;

    public function __construct(
        protected Schedule $schedule,
        protected string $defaultTimezone = 'UTC',
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'schedule:list [--timezone=TIMEZONE] [--environment=ENVIRONMENT] [--next] [--json]',
            0,
            0,
            dict[
                'timezone' => OptionType::VALUE,
                'environment' => OptionType::VALUE,
                'next' => OptionType::FLAG,
                'json' => OptionType::FLAG,
            ],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $environment = $input->option('environment');
        $events = $environment is null
            ? $this->schedule->events()
            : $this->schedule->eventsForEnvironments(vec[$environment]);
        if (C\is_empty($events)) {
            if ($input->flag('json')) {
                await $this->getOutput()->writeln('[]');
            } else {
                await $this->info(
                    '   INFO  No scheduled tasks have been defined.',
                );
            }
            return;
        }
        $timezone = new \DateTimeZone(
            $input->option('timezone') ?? $this->defaultTimezone,
        );
        $events = $this->sortEvents($events, $timezone);
        await $this->display($events, $timezone);
    }

    protected async function displayJson(
        vec<Event> $events,
        \DateTimeZone $timezone,
    ): Awaitable<void> {
        $rows = vec[];
        $chosen = $this->option('timezone');
        foreach ($events as $event) {
            $eventTimezone = $chosen is null
                ? $this->getTimezoneForEvent($event)
                : $timezone;
            $nextDueDate =
                $this->getNextDueDateForEvent($event, $eventTimezone);
            $hasMutex = await $event->mutex->exists($event);
            foreach (
                CronExpressionTimezoneConverter::forEvent(
                    $event,
                    $eventTimezone,
                ) as $expression
            )
                $rows[] = dict[
                    'expression' => $expression,
                    'command' => $this->commandFor($event),
                    'description' => $event->description,
                    'next_due_date' => $nextDueDate->format('Y-m-d H:i:s P'),
                    'next_due_date_human' => $this->diffForHumans($nextDueDate),
                    'timezone' => $eventTimezone->getName(),
                    'has_mutex' => $hasMutex,
                    'repeat_seconds' =>
                        $event->isRepeatable() ? $event->repeatSeconds : null,
                    'environments' => $event->environments,
                    'on_one_server' => $event->onOneServer,
                ];
        }
        await $this->getOutput()->writeln(\json_encode($rows) as string);
    }

    protected async function displayForCli(
        vec<Event> $events,
        \DateTimeZone $timezone,
    ): Awaitable<void> {
        $terminalWidth = self::getTerminalWidth();
        $expressionSpacing =
            $this->getCronExpressionSpacing($events, $timezone);
        $repeatExpressionSpacing = $this->getRepeatExpressionSpacing($events);
        $lines = vec[''];
        foreach ($events as $event) {
            foreach (
                CronExpressionTimezoneConverter::forEvent($event, $timezone) as
                    $converted
            ) {
                foreach (
                    await $this->listEvent(
                        $event,
                        $terminalWidth,
                        $expressionSpacing,
                        $repeatExpressionSpacing,
                        $timezone,
                        $converted,
                    ) as $line
                ) {
                    if ($line !== '') $lines[] = $line;
                }
            }
        }
        $lines[] = '';
        foreach ($lines as $line)
            await $this->line($line);
    }

    private function getCronExpressionSpacing(
        vec<Event> $events,
        \DateTimeZone $timezone,
    ): vec<int> {
        $rows = Vec\flatten(Vec\map(
            $events,
            $event ==> Vec\map(
                CronExpressionTimezoneConverter::forEvent($event, $timezone),
                $expression ==> Vec\map(
                    Regex\split($expression, re'/\s+/'),
                    $field ==> Str\length($field),
                ),
            ),
        ));
        $first = $rows[0] ?? vec[];
        return Vec\map_with_key(
            $first,
            ($index, $_) ==>
                Math\max(Vec\map($rows, $row ==> $row[$index] ?? 0)) ?? 0,
        );
    }

    private function getRepeatExpressionSpacing(vec<Event> $events): int {
        return Math\max(Vec\map(
            $events,
            $event ==> Str\length($this->getRepeatExpression($event)),
        )) ??
            0;
    }

    private async function listEvent(
        Event $event,
        int $terminalWidth,
        vec<int> $expressionSpacing,
        int $repeatExpressionSpacing,
        \DateTimeZone $timezone,
        ?string $convertedExpression = null,
    ): Awaitable<vec<string>> {
        $expression = $this->formatCronExpression(
            $convertedExpression ?? $event->expression,
            $expressionSpacing,
        );
        $repeatExpression = Str\pad_right(
            $this->getRepeatExpression($event),
            $repeatExpressionSpacing,
        );
        $command = $this->commandFor($event);
        $description = $event->description ?? '';
        $command = Str\length($command) > 1 ? $command.' ' : '';
        $nextDueDateLabel = 'Next Due:';
        $nextDueDate = $this->getNextDueDateForEvent($event, $timezone);
        $nextDue = $this->getOutput()->isVerbose()
            ? (string)$nextDueDate->format('Y-m-d H:i:s P')
            : $this->diffForHumans($nextDueDate);
        $hasMutex = await $event->mutex->exists($event) ? 'Has Mutex › ' : '';
        $dots = Str\repeat('.', Math\maxva(
            $terminalWidth -
                (int)\mb_strwidth(
                    $expression.
                    $repeatExpression.
                    $command.
                    $nextDueDateLabel.
                    $nextDue.
                    $hasMutex,
                ) -
                8,
            0,
        ));
        return vec[
            Str\format(
                '  %s %s %s%s %s%s %s',
                $expression,
                $repeatExpression,
                $command,
                $dots,
                $hasMutex,
                $nextDueDateLabel,
                $nextDue,
            ),
            $this->getOutput()->isVerbose() && Str\length($description) > 1
                ? Str\format(
                    '  %s%s %s',
                    Str\repeat(' ', Str\length($expression) + 2),
                    '⇁',
                    $description,
                )
                : '',
        ];
    }

    private function commandFor(Event $event): string {
        $command = $event->command ?? '';
        if (!$this->getOutput()->isVerbose())
            $command = Event::normalizeCommand($command);
        if ($event is CallbackEvent) {
            $command = $event->getSummaryForDisplay();
            if ($command === 'Closure' || $command === 'Callback')
                $command = 'Closure at: '.$this->getClosureLocation($event);
        }
        return $command;
    }

    private function getRepeatExpression(Event $event): string {
        $seconds = $event->repeatSeconds;
        return $seconds is nonnull ? (string)$seconds.'s ' : '';
    }

    private function sortEvents(
        vec<Event> $events,
        \DateTimeZone $timezone,
    ): vec<Event> {
        return $this->option('next') is nonnull
            ? Vec\sort_by(
                $events,
                $event ==> $this->getNextDueDateForEvent($event, $timezone)
                    ->getTimestamp(),
            )
            : $events;
    }

    protected function display(
        vec<Event> $events,
        \DateTimeZone $timezone,
    ): Awaitable<void> {
        return $this->option('json') is nonnull
            ? $this->displayJson($events, $timezone)
            : $this->displayForCli($events, $timezone);
    }

    private function getNextDueDateForEvent(
        Event $event,
        \DateTimeZone $timezone,
    ): \DateTimeImmutable {
        $now = $event->currentTime();
        $eventZone = $event->timezone;
        if ($eventZone is nonnull)
            $now = $now->setTimezone(new \DateTimeZone($eventZone));
        $cron = new CronExpression($event->expression);
        $nextDueDate = $cron->getNextRunDate($now)->setTimezone($timezone);
        $repeatSeconds = $event->repeatSeconds;
        if ($repeatSeconds is null) return $nextDueDate;
        $previousDueDate = $cron->getPreviousRunDate($now, 0, true);
        $seconds = $now->getTimestamp();
        if ($seconds - $seconds % 60 !== $previousDueDate->getTimestamp())
            return $nextDueDate;
        // The end of this second, rounded up to the repeat interval.
        $next = (int)(
            Math\ceil((float)($seconds + 1) / (float)$repeatSeconds) *
            (float)$repeatSeconds
        );
        return
            (new \DateTimeImmutable('@'.(string)$next))->setTimezone($timezone);
    }

    private function getTimezoneForEvent(Event $event): \DateTimeZone {
        return new \DateTimeZone(
            $event->timezone ?? (string)\date_default_timezone_get(),
        );
    }

    private function formatCronExpression(
        string $expression,
        vec<int> $spacing,
    ): string {
        $expressions = Regex\split($expression, re'/\s+/');
        return Str\join(
            Vec\map_with_key(
                $spacing,
                ($index, $length) ==>
                    Str\pad_right($expressions[$index] ?? '', $length),
            ),
            ' ',
        );
    }

    // Where the event's closure is defined, as file:line.
    private function getClosureLocation(CallbackEvent $event): string {
        $property = (new \ReflectionClass(CallbackEvent::class))
            ->getProperty('callback');
        $property->setAccessible(true);
        $callback = $property->getValue($event);
        if ($callback is \Closure) {
            $function = new \ReflectionFunction($callback);
            return Str\format(
                '%s:%d',
                (string)$function->getFileName(),
                (int)$function->getStartLine(),
            );
        }
        return 'Callback';
    }

    // Carbon's diffForHumans() for a date against now: the largest whole
    // unit, as "5 minutes from now" or "2 hours ago".
    private function diffForHumans(\DateTimeImmutable $date): string {
        $difference = $date->getTimestamp() -
            $this->schedule->currentTime()->getTimestamp();
        $future = $difference >= 0;
        $seconds = Math\abs($difference);
        $units = vec[
            tuple('year', 31536000),
            tuple('month', 2592000),
            tuple('week', 604800),
            tuple('day', 86400),
            tuple('hour', 3600),
            tuple('minute', 60),
            tuple('second', 1),
        ];
        $text = '0 seconds';
        foreach ($units as list($unit, $size)) {
            $count = Math\int_div($seconds, $size);
            if ($count >= 1) {
                $text = (string)$count.' '.$unit.($count === 1 ? '' : 's');
                break;
            }
        }
        return $text.($future ? ' from now' : ' ago');
    }

    public static function getTerminalWidth(): int {
        $resolver = self::$terminalWidthResolver;
        if ($resolver is nonnull) return $resolver();
        $columns = \getenv('COLUMNS');
        return $columns is string && (int)$columns > 0 ? (int)$columns : 80;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API for tests. */
    public static function resolveTerminalWidthUsing(
        ?(function(): int) $resolver,
    ): void {
        self::$terminalWidthResolver = $resolver;
    }
}
