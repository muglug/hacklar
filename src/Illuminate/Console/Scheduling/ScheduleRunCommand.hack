namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Cache\Repository as Cache;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Console\Events\{
    ScheduledTaskFailed,
    ScheduledTaskFinished,
    ScheduledTaskSkipped,
    ScheduledTaskStarting,
};
use type Illuminate\Container\Container;
use type HackCompat\Foundation\ApplicationEnvironment as ApplicationContract;
use type Illuminate\Events\Dispatcher;
use type Hacklar\OptionType;

/**
 * Laravel's schedule:run command. Events dispatch through the schedule's
 * event dispatcher. A failed task is reported to the logger, where
 * Laravel reports it to the exception handler, and the command still
 * exits 0, as Laravel's does. Laravel's output components are plain lines
 * here: each task prints its start time, command, runtime and DONE or
 * FAIL. Repeating (sub-minute) events re-check every 100ms until the end
 * of the minute, sleeping through Sleep as Laravel does; tests with a
 * frozen Hacklar\Clock fake Sleep and advance the clock in a
 * whenFakingSleep() callback.
 */
final class ScheduleRunCommand extends \Illuminate\Console\Command {
    protected ?\DateTimeImmutable $startedAt = null;

    protected bool $eventsRan = false;

    protected Dispatcher<SchedulingEvent> $dispatcher;

    public function __construct(
        protected Schedule $schedule,
        protected Cache $cache,
        protected ApplicationContract $laravel,
        protected Container $container,
        protected ?\Illuminate\Log\Logger $logger = null,
        protected ?\Hacklar\Clock $clock = null,
    ) {
        $this->dispatcher = $schedule->eventDispatcher();
    }

    public function register(Artisan $artisan): void {
        $artisan->options(
            'schedule:run [--whisper]',
            0,
            0,
            dict['whisper' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $this->startedAt = $this->schedule->currentTime();
        $this->eventsRan = false;
        $events = await $this->schedule->dueEvents($this->laravel);
        $paused = await $this->isPaused();
        foreach ($events as $event) {
            if ($paused && !$event->runsWhenPaused()) {
                await $this->dispatcher->dispatch(
                    new ScheduledTaskSkipped(
                        $event,
                        ScheduledTaskSkipReason::Paused,
                    ),
                );
                continue;
            }
            if (!await $event->filtersPass()) {
                await $this->dispatcher->dispatch(new ScheduledTaskSkipped(
                    $event,
                    ScheduledTaskSkipReason::ConditionNotMet,
                ));
                continue;
            }
            if (!$this->eventsRan) await $this->newLine();
            if ($event->onOneServer) {
                await $this->runSingleServerEvent($event);
            } else {
                await $this->runEvent($event);
            }
            $this->eventsRan = true;
        }
        $repeatable = Vec\filter($events, $event ==> $event->isRepeatable());
        if (!C\is_empty($repeatable)) await $this->repeatEvents($repeatable);
        if (!$this->eventsRan) {
            if (!$input->flag('whisper'))
                await $this->info(
                    '   INFO  No scheduled commands are ready to run.',
                );
        } else {
            await $this->newLine();
        }
    }

    protected async function runSingleServerEvent(
        Event $event,
    ): Awaitable<void> {
        if (await $this->schedule->serverShouldRun($event, $this->started())) {
            await $this->runEvent($event);
        } else {
            await $this->dispatcher->dispatch(new ScheduledTaskSkipped(
                $event,
                ScheduledTaskSkipReason::RanOnAnotherServer,
            ));
            await $this->info(Str\format(
                '   INFO  Skipping [%s] because the command already ran on another server.',
                $event->getSummaryForDisplay(),
            ));
        }
    }

    protected async function runEvent(Event $event): Awaitable<void> {
        $summary = $event->getSummaryForDisplay();
        $command = $event is CallbackEvent
            ? $summary
            : Str\trim(
                Str\replace($event->command ?? '', Artisan::phpBinary(), ''),
            );
        $description = Str\format(
            '%s Running [%s]%s',
            (string)$event->currentTime()->format('Y-m-d H:i:s'),
            $command,
            $event->runInBackground ? ' in background' : '',
        );
        $start = (float)\microtime(true);
        $succeeded = false;
        await $this->dispatcher->dispatch(new ScheduledTaskStarting($event));
        try {
            await $event->run($this->container);
            await $this->dispatcher->dispatch(new ScheduledTaskFinished(
                $event,
                Math\round((float)\microtime(true) - $start, 2),
            ));
            $this->eventsRan = true;
            // A task skipped as overlapping has no exit code, which
            // Laravel's loose comparison treats as success.
            $exitCode = $event->exitCode;
            if (
                $exitCode is nonnull &&
                $exitCode !== 0 &&
                !$event->runInBackground
            )
                throw new \Exception(
                    'Scheduled command ['.
                    ($event->command ?? '').
                    '] failed with exit code ['.
                    (string)$event->exitCode.
                    '].',
                );
            $succeeded = true;
        } catch (\Throwable $e) {
            await $this->dispatcher->dispatch(new ScheduledTaskFailed(
                $event,
                $e,
                Math\round((float)\microtime(true) - $start, 2),
            ));
            $this->report($event, $e);
        }
        $milliseconds =
            Math\round(((float)\microtime(true) - $start) * 1000.0, 2);
        await $this->line(Str\format(
            '  %s %.2fms %s',
            $description,
            $milliseconds,
            $succeeded ? 'DONE' : 'FAIL',
        ));
        if (!($event is CallbackEvent))
            await $this->line('  ⇂ '.$event->getSummaryForDisplay());
    }

    // Laravel hands the exception to the exception handler.
    private function report(Event $event, \Throwable $e): void {
        $logger = $this->logger;
        if ($logger is null) {
            \error_log(
                'Scheduled task '.
                $event->getSummaryForDisplay().
                ' failed: '.
                $e->getMessage(),
            );
            return;
        }
        $logger->log(\Hacklar\LogLevel::ERROR, 'Scheduled task failed', dict[
            'task' => $event->getSummaryForDisplay(),
            'exception' => \get_class($e),
            'message' => $e->getMessage(),
        ]);
    }

    protected async function repeatEvents(vec<Event> $events): Awaitable<void> {
        $hasEnteredMaintenanceMode = false;
        $started = $this->started();
        $startedAt = (int)$started->format('U');
        $endOfMinute = ($startedAt - $startedAt % 60 + 60) * 1000000 - 1;
        while ($this->microseconds() <= $endOfMinute) {
            $paused = await $this->isPaused();
            foreach ($events as $event) {
                if (await $this->shouldInterrupt()) return;
                if (!$event->shouldRepeatNow()) continue;
                if ($this->microseconds() > $endOfMinute) return;
                if (!$hasEnteredMaintenanceMode)
                    $hasEnteredMaintenanceMode = await $this->laravel
                        ->isDownForMaintenance();
                if (
                    $hasEnteredMaintenanceMode &&
                    !$event->runsInMaintenanceMode()
                )
                    continue;
                if ($paused && !$event->runsWhenPaused()) {
                    await $this->dispatcher->dispatch(new ScheduledTaskSkipped(
                        $event,
                        ScheduledTaskSkipReason::Paused,
                    ));
                    continue;
                }
                if (!await $event->filtersPass()) {
                    await $this->dispatcher->dispatch(new ScheduledTaskSkipped(
                        $event,
                        ScheduledTaskSkipReason::ConditionNotMet,
                    ));
                    continue;
                }
                if ($event->onOneServer) {
                    await $this->runSingleServerEvent($event);
                } else {
                    await $this->runEvent($event);
                }
                $this->eventsRan = true;
            }
            await $this->sleep(100000);
        }
    }

    protected async function isPaused(): Awaitable<bool> {
        if (!Schedule::$pausable) return false;
        $paused = await $this->cache->get('illuminate:schedule:paused', false);
        return $paused === true || $paused === 1 || $paused === '1';
    }

    protected function shouldInterrupt(): Awaitable<bool> {
        return $this->schedule->hasBeenInterruptedSince($this->started());
    }

    private function started(): \DateTimeImmutable {
        $started = $this->startedAt;
        invariant($started is nonnull, 'schedule:run has not started');
        return $started;
    }

    private function microseconds(): int {
        return $this->clock?->microseconds() ??
            \Hacklar\Clock::systemMicroseconds();
    }

    private async function sleep(int $microseconds): Awaitable<void> {
        await \Illuminate\Support\Sleep::usleep($microseconds)->goodnight();
    }
}
