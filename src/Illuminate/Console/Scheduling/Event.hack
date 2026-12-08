namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, File, Str};
use type Illuminate\Console\Application;
use type Illuminate\Contracts\Container\Container;
use type HackCompat\Foundation\ApplicationEnvironment as ApplicationContract;
use type Illuminate\Support\Stringable;
use type HackCompat\Cron\CronExpression;

// A lifecycle callback: it receives the event and may do I/O.
type ScheduledEventCallback = (function(Event): Awaitable<void>);

// A lifecycle callback that also receives the captured command output.
type ScheduledEventOutputCallback = (function(
    Event,
    Stringable,
): Awaitable<void>);

// Laravel's createMutexNameUsing() takes a name or a resolver.
case type MutexName = string | (function(Event): string);

// Runs a command event inside this process and returns its exit code.
type ScheduledEventRunner = (function(Event): Awaitable<int>);

/**
 * Laravel's scheduled event: a shell command run on a cron expression.
 *
 * Hack differences: callbacks receive the event and return awaitables
 * (Laravel resolves their parameters from the container), and the mutex,
 * filter and callback steps are awaitable. "Now" comes from the optional
 * Hacklar\Clock, which stands in for Carbon's test clock. An event made by
 * Schedule::command() while the console application is bound runs the
 * command in this process through that application (runInProcess());
 * Laravel always starts an Artisan subprocess. Background events still
 * run in a subprocess and report back through schedule:finish. Output
 * captured by storeOutput() goes to the system temporary directory
 * (Laravel: storage/logs). The e-mail output methods send through the
 * container's Mailer. Not ported: releasing the mutex from SIGTERM/SIGINT
 * handlers (ensureMutexIsReleasedOnSignal; HHVM cannot await in a signal
 * handler), Laravel Cloud output streaming, macros and
 * the Stringable parameter sniffing in then(), onSuccess() and
 * onFailure(); use the *WithOutput methods.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's base event; CallbackEvent and tests extend it. */
class Event {
    use ManagesFrequencies;
    use \Illuminate\Support\Traits\Tappable;

    public ?string $command;

    // Where the command output goes.
    public string $output = '/dev/null';

    public bool $shouldAppendOutput = false;

    protected vec<(function(Container): Awaitable<void>)> $beforeCallbacks =
        vec[];

    protected vec<(function(Container): Awaitable<void>)> $afterCallbacks =
        vec[];

    public EventMutex $mutex;

    public ?(function(Event): string) $mutexNameResolver = null;

    // When the filters last ran, in microseconds.
    protected ?int $lastChecked = null;

    public ?int $exitCode = null;

    public bool $skippedBecauseOverlapping = false;

    protected ?ScheduledEventRunner $runner = null;

    public function __construct(
        EventMutex $mutex,
        ?string $command,
        ?string $timezone = null,
        protected ?\Hacklar\Clock $clock = null,
    ) {
        $this->mutex = $mutex;
        $this->command = $command;
        $this->timezone = $timezone;
        $this->output = $this->getDefaultOutput();
    }

    public function getDefaultOutput(): string {
        return '/dev/null';
    }

    // Runs the command in this process instead of a subprocess. Schedule
    // sets this for Artisan commands when the console application is
    // bound.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent API. */
    public function runInProcess(ScheduledEventRunner $runner): this {
        $this->runner = $runner;
        return $this;
    }

    public async function run(Container $container): Awaitable<mixed> {
        $this->skippedBecauseOverlapping = false;
        if (await $this->shouldSkipDueToOverlapping()) {
            $this->skippedBecauseOverlapping = true;
            return null;
        }
        if ($this->runInBackground) {
            await $this->start($container);
            return null;
        }
        $exitCode = await $this->start($container);
        await $this->finish($container, $exitCode);
        return null;
    }

    public async function shouldSkipDueToOverlapping(): Awaitable<bool> {
        if (!$this->withoutOverlapping) return false;
        return !(await $this->mutex->create($this));
    }

    public function isRepeatable(): bool {
        return $this->repeatSeconds is nonnull;
    }

    public function shouldRepeatNow(): bool {
        $lastChecked = $this->lastChecked;
        $repeatSeconds = $this->repeatSeconds;
        return $repeatSeconds is nonnull &&
            $lastChecked is nonnull &&
            $this->microseconds() - $lastChecked >= $repeatSeconds * 1000000;
    }

    protected async function start(Container $container): Awaitable<int> {
        try {
            await $this->callBeforeCallbacks($container);
            return await $this->execute($container);
        } catch (\Throwable $exception) {
            await $this->removeMutex();
            throw $exception;
        }
    }

    protected async function execute(Container $container): Awaitable<int> {
        $runner = $this->runner;
        if ($runner is nonnull && !$this->runInBackground)
            return await $runner($this);
        $factory = $container->bound<\Illuminate\Process\Factory>()
            ? $container->make<\Illuminate\Process\Factory>()
            : new \Illuminate\Process\Factory();
        $result = await $factory->newPendingProcess()
            ->forever()
            ->run($this->buildCommand());
        return $result->exitCode() ?? 1;
    }

    public async function finish(
        Container $container,
        int $exitCode,
    ): Awaitable<void> {
        $this->exitCode = $exitCode;
        try {
            await $this->callAfterCallbacks($container);
        } finally {
            await $this->removeMutex();
        }
    }

    public async function callBeforeCallbacks(
        Container $container,
    ): Awaitable<void> {
        foreach ($this->beforeCallbacks as $callback)
            await $callback($container);
    }

    public async function callAfterCallbacks(
        Container $container,
    ): Awaitable<void> {
        foreach ($this->afterCallbacks as $callback)
            await $callback($container);
    }

    public function buildCommand(): string {
        return (new CommandBuilder())->buildCommand($this);
    }

    public async function isDue(ApplicationContract $app): Awaitable<bool> {
        if (!$this->runsInMaintenanceMode()) {
            if (await $app->isDownForMaintenance()) return false;
        }
        return $this->expressionPasses() &&
            $this->runsInEnvironment($app->environment());
    }

    public function runsInMaintenanceMode(): bool {
        return $this->evenInMaintenanceMode;
    }

    public function runsWhenPaused(): bool {
        return $this->evenWhenPaused;
    }

    protected function expressionPasses(): bool {
        $date = $this->currentTime();
        $timezone = $this->timezone;
        if ($timezone is nonnull)
            $date = $date->setTimezone(new \DateTimeZone($timezone));
        return (new CronExpression($this->expression))->isDue($date);
    }

    public function runsInEnvironment(string $environment): bool {
        return C\is_empty($this->environments) ||
            C\contains($this->environments, $environment);
    }

    // Laravel passes the application to resolve callback parameters;
    // filters here receive the event.
    public async function filtersPass(): Awaitable<bool> {
        $this->lastChecked = $this->microseconds();
        foreach ($this->filters as $callback)
            if (!await $callback($this)) return false;
        foreach ($this->rejects as $callback)
            if (await $callback($this)) return false;
        return true;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function storeOutput(): this {
        $this->ensureOutputIsBeingCaptured();
        return $this;
    }

    public function sendOutputTo(string $location, bool $append = false): this {
        $this->output = $location;
        $this->shouldAppendOutput = $append;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function appendOutputTo(string $location): this {
        return $this->sendOutputTo($location, true);
    }

    protected function ensureOutputIsBeingCaptured(): void {
        if ($this->output === $this->getDefaultOutput())
            $this->sendOutputTo(
                \sys_get_temp_dir().
                '/schedule-'.
                \sha1($this->mutexName()).
                '.log',
            );
    }

    // E-mail the results of the scheduled operation, through the
    // container's Mailer once the event finishes.
    public function emailOutputTo(
        \Illuminate\Mail\MailAddresses $addresses,
        bool $onlyIfOutputExists = true,
    ): this {
        $this->ensureOutputIsBeingCaptured();
        $this->afterCallbacks[] = async (Container $container) ==> {
            await $this->emailOutput(
                $container->make<\Illuminate\Contracts\Mail\Mailer>(),
                $addresses,
                $onlyIfOutputExists,
            );
        };
        return $this;
    }

    // E-mail the results of the scheduled operation if it produces output.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function emailWrittenOutputTo(
        \Illuminate\Mail\MailAddresses $addresses,
    ): this {
        return $this->emailOutputTo($addresses, true);
    }

    // E-mail the results of the scheduled operation if it fails.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function emailOutputOnFailure(
        \Illuminate\Mail\MailAddresses $addresses,
    ): this {
        $this->ensureOutputIsBeingCaptured();
        $this->afterCallbacks[] = async (Container $container) ==> {
            if ($this->exitCode === 0) return;
            await $this->emailOutput(
                $container->make<\Illuminate\Contracts\Mail\Mailer>(),
                $addresses,
                false,
            );
        };
        return $this;
    }

    // E-mail the output of the event to the recipients.
    protected async function emailOutput(
        \Illuminate\Contracts\Mail\Mailer $mailer,
        \Illuminate\Mail\MailAddresses $addresses,
        bool $onlyIfOutputExists = true,
    ): Awaitable<void> {
        $text = '';
        if ($this->output !== '' && \is_file($this->output)) {
            $file = File\open_read_only($this->output);
            using ($file->closeWhenDisposed()) {
                $text = await $file->readAllAsync();
            }
        }
        if ($onlyIfOutputExists && $text === '') return;
        await $mailer->raw($text, $message ==> {
            $message->to($addresses)->subject($this->getEmailSubject());
        });
    }

    // Get the e-mail subject line for output results.
    protected function getEmailSubject(): string {
        $description = $this->description;
        if ($description is nonnull && $description !== '') return $description;
        return 'Scheduled Job Output For ['.($this->command ?? '').']';
    }

    public function pingBefore(string $url): this {
        $this->beforeCallbacks[] = $this->pingCallback($url);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pingBeforeIf(bool $value, string $url): this {
        return $value ? $this->pingBefore($url) : $this;
    }

    public function thenPing(string $url): this {
        $this->afterCallbacks[] = $this->pingCallback($url);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function thenPingIf(bool $value, string $url): this {
        return $value ? $this->thenPing($url) : $this;
    }

    public function pingOnSuccess(string $url): this {
        $ping = $this->pingCallback($url);
        $this->afterCallbacks[] = async (Container $container) ==> {
            if ($this->exitCode === 0) await $ping($container);
        };
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pingOnSuccessIf(bool $value, string $url): this {
        return $value ? $this->pingOnSuccess($url) : $this;
    }

    public function pingOnFailure(string $url): this {
        $ping = $this->pingCallback($url);
        $this->afterCallbacks[] = async (Container $container) ==> {
            if ($this->exitCode !== 0) await $ping($container);
        };
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pingOnFailureIf(bool $value, string $url): this {
        return $value ? $this->pingOnFailure($url) : $this;
    }

    // A GET request to $url. A connection failure is written to the error
    // log, where Laravel reports it to the exception handler.
    protected function pingCallback(string $url): (function(
        Container,
    ): Awaitable<void>) {
        return async (Container $container) ==> {
            try {
                await $this->getHttpClient($container)
                    ->timeout(30)
                    ->get($url);
            } catch (\Illuminate\Http\Client\ConnectionException $e) {
                \error_log(
                    'Scheduled ping to '.$url.' failed: '.$e->getMessage(),
                );
            }
        };
    }

    protected function getHttpClient(
        Container $container,
    ): \Illuminate\Http\Client\PendingRequest {
        $factory = $container->bound<\Illuminate\Http\Client\Factory>()
            ? $container->make<\Illuminate\Http\Client\Factory>()
            : new \Illuminate\Http\Client\Factory();
        return $factory->createPendingRequest();
    }

    public function before(ScheduledEventCallback $callback): this {
        $this->beforeCallbacks[] = $_ ==> $callback($this);
        return $this;
    }

    public function after(ScheduledEventCallback $callback): this {
        return $this->then($callback);
    }

    public function then(ScheduledEventCallback $callback): this {
        $this->afterCallbacks[] = $_ ==> $callback($this);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function thenWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        $this->ensureOutputIsBeingCaptured();
        return $this->then(
            $this->withOutputCallback($callback, $onlyIfOutputExists),
        );
    }

    public function onSuccess(ScheduledEventCallback $callback): this {
        return $this->then(async $event ==> {
            if ($event->exitCode === 0) await $callback($event);
        });
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function onSuccessWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        $this->ensureOutputIsBeingCaptured();
        return $this->onSuccess(
            $this->withOutputCallback($callback, $onlyIfOutputExists),
        );
    }

    public function onFailure(ScheduledEventCallback $callback): this {
        return $this->then(async $event ==> {
            if ($event->exitCode !== 0) await $callback($event);
        });
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function onFailureWithOutput(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): this {
        $this->ensureOutputIsBeingCaptured();
        return $this->onFailure(
            $this->withOutputCallback($callback, $onlyIfOutputExists),
        );
    }

    protected function withOutputCallback(
        ScheduledEventOutputCallback $callback,
        bool $onlyIfOutputExists = false,
    ): ScheduledEventCallback {
        return async (Event $event) ==> {
            $output = '';
            if ($this->output !== '' && \is_file($this->output)) {
                $file = File\open_read_only($this->output);
                using ($file->closeWhenDisposed()) {
                    $output = await $file->readAllAsync();
                }
            }
            if ($onlyIfOutputExists && $output === '') return;
            await $callback($event, new Stringable($output));
        };
    }

    public function getSummaryForDisplay(): string {
        $description = $this->description;
        if ($description is nonnull) return $description;
        return $this->buildCommand();
    }

    // The next due date in the event's timezone, from now unless
    // $currentTime is given.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function nextRunDate(
        ?\DateTimeInterface $currentTime = null,
        int $nth = 0,
        bool $allowCurrentDate = false,
    ): \DateTimeImmutable {
        return (new CronExpression($this->getExpression()))->getNextRunDate(
            $currentTime ?? $this->currentTime(),
            $nth,
            $allowCurrentDate,
            $this->timezone,
        );
    }

    public function getExpression(): string {
        return $this->expression;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function preventOverlapsUsing(EventMutex $mutex): this {
        $this->mutex = $mutex;
        return $this;
    }

    public function mutexName(): string {
        $mutexNameResolver = $this->mutexNameResolver;
        if ($mutexNameResolver is nonnull) return $mutexNameResolver($this);
        return 'framework/schedule-'.
            \sha1(
                $this->expression.self::normalizeCommand($this->command ?? ''),
            );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function createMutexNameUsing(MutexName $mutexName): this {
        $this->mutexNameResolver =
            $mutexName is string ? ($_ ==> $mutexName) : $mutexName;
        return $this;
    }

    protected async function removeMutex(): Awaitable<void> {
        if ($this->withoutOverlapping) await $this->mutex->forget($this);
    }

    // The command with the HHVM and Artisan binaries written as Laravel's
    // `php` and the bare artisan script.
    public static function normalizeCommand(string $command): string {
        return Str\replace_every($command, dict[
            Application::phpBinary() => 'php',
            Application::artisanBinary() => Str\replace_every(
                Application::artisanBinary(),
                dict["'" => '', '"' => ''],
            ),
        ]);
    }

    // Laravel's withoutOverlapping also skips the event while another
    // process holds the mutex.
    public function withoutOverlapping(
        int $expiresAt = 1440,
        bool $releaseOnTerminationSignals = true,
    ): this {
        $this->withoutOverlapping = true;
        $this->expiresAt = $expiresAt;
        $this->releaseOnTerminationSignals = $releaseOnTerminationSignals;
        return
            $this->skip(async $event ==> await $event->mutex->exists($event));
    }

    // Now, from the clock when one is set, in the default timezone.
    public function currentTime(): \DateTimeImmutable {
        $microseconds = $this->microseconds();
        $seconds = \HH\Lib\Math\int_div($microseconds, 1000000);
        return (
            \DateTimeImmutable::createFromFormat(
                'U.u',
                Str\format(
                    '%d.%06d',
                    $seconds,
                    $microseconds - $seconds * 1000000,
                ),
            ) as \DateTimeImmutable
        )->setTimezone(new \DateTimeZone(\date_default_timezone_get()));
    }

    protected function microseconds(): int {
        return $this->clock?->microseconds() ??
            \Hacklar\Clock::systemMicroseconds();
    }
}
