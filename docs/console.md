# Console commands and scheduling

## Commands

Register application CLI commands with `Console::command` in `App\commands`. The registry supplies help and checks positional argument counts.

Pass a compiled command route file to `withCommands()` or the `commands` option in `withRouting()`. The file's callback receives the console registry and the service container after provider boot. The example registers `key:generate` in `example/routes/console.hack`.

The CLI uses HSL request handles for stdin, stdout, and stderr. Register a command with `Console::interactive` to receive a `ConsoleIO`. Await `ask`, `choice`, or `confirm` for prompts. Use `select` and `multiSelect` for numbered menus with typed values, labels, and optional hints. Piped input and `-n` use prompt defaults. Commands that process piped data directly can await `readLine` until EOF. Use `line` or `out` for normal output and `error` for diagnostics. Use `progressEach` for collections, `progress` for manual updates, or `spin` for work with no known total. Piped output receives only the final progress message. `-q` suppresses normal output and `-v` through `-vvv` enable increasing verbosity. Tests can inject HSL memory handles.

Await `ConsoleIO::secret` for input that should stay hidden. Its optional default stays hidden too. Interactive prompts use the HSL stdin handle and require a POSIX shell and `stty` to control and restore terminal echo. In unattended mode the prompt uses its default or exits with a usage error.

Use `help COMMAND` or `COMMAND --help` for command usage. Register switches and valued options with `Console::options`. The worker accepts combined switches, for example `queue:work --stop-when-empty --max-jobs 100`.

Use `ConsoleIO::deferred()` to queue in-process work or event dispatch from a command. The command drains those callbacks before returning its exit status.

Subscribe through the console application's `events()` dispatcher to receive `CommandStarting` and `CommandFinished` for registered commands. Both carry the command name, original arguments and configured output. Completion reports the exit status after deferred output drains.

`Illuminate\Console\Command` classes get their IO methods from `Concerns\InteractsWithIO`. They render Laravel's view components through `$this->components`, also available as `outputComponents()`. The components are `info`, `success`, `warn`, `error`, `line`, `alert`, `bulletList`, `twoColumnDetail`, `task`, `ask`, `askWithCompletion`, `choice`, `confirm` and `secret`. Plain ANSI escapes replace Termwind. Style tags such as `<fg=red;options=bold>` become escape sequences on a terminal and are removed when output is piped. The terminal width comes from `COLUMNS` and defaults to 80. `task()` awaits an async callback that returns a `TaskResult`.

## Scaffolding

Generate an application job with `bin/scaffold job SendInvoice` or a console command with `bin/scaffold command ImportPeople`. The CLI equivalents are `make:job CLASS` and `make:command CLASS`. Edit the generated handler and rebuild HHBC. Its registration lives in a generated manifest so a worker can resolve a new job in authoritative mode. After adding or removing classes manually, run `bin/scaffold --refresh`.

## Testing commands

`Testing\ConsoleCommand::run` executes the same command registry in process. Pass an argument vector and optional scripted input. The result captures stdout and stderr separately and supports exit-code and output assertions. Scripted secrets use HSL memory handles so tests can supply input without a terminal.

## Scheduling

The scheduler is Laravel's `Illuminate\Console\Scheduling`. Run `schedule:run` from cron once a minute. The example queues an announcement each hour with `onOneServer()`. Set `SCHEDULE_ANNOUNCEMENT_CRON` to change its expression.

Build a `Schedule` with an optional time zone and a container. The container supplies the cache `Factory` for the overlap and single-server mutexes, the bus `Dispatcher` for `job()`, and an optional `Hacklar\Clock`. Register closures with `call`, Artisan commands with `command`, shell commands with `exec` and bus commands with `job`. A `Hacklar\QueuedCommand` goes to the queue; a closure runs through the dispatcher. Laravel's frequency methods, `cron`, `between`, `timezone`, `environments`, `evenInMaintenanceMode`, `withoutOverlapping`, `onOneServer`, `runInBackground`, `when`, `skip` and `group` work as in Laravel. `when` and `skip` take a boolean or a closure that receives the event and returns `Awaitable<bool>`.

Hooks also receive the event and return awaitables: `before`, `after`, `onSuccess` and `onFailure`. To read captured output, use `thenWithOutput`, `onSuccessWithOutput` and `onFailureWithOutput`. Listen on `$schedule->eventDispatcher()` for `ScheduledTaskStarting`, `ScheduledTaskFinished`, `ScheduledTaskFailed`, `ScheduledTaskSkipped`, `SchedulePaused` and `ScheduleResumed`. `whenTaskRunsLongerThan` reports slow tasks.

When the console `Application` is bound in the schedule's container, `command()` runs the command in the same process; otherwise it starts an Artisan subprocess, as Laravel does. Background events run in a subprocess and report back through `schedule:finish`.

The commands are `schedule:run`, `schedule:work`, `schedule:list`, `schedule:test`, `schedule:interrupt`, `schedule:pause`, `schedule:resume` (also `schedule:continue`), `schedule:clear-cache` and the hidden `schedule:finish`. Like Laravel, `schedule:run` reports a failed task and still exits 0. Sub-minute events repeat until the end of the minute, and `schedule:interrupt` stops that loop. `schedule:work` starts a `schedule:run` subprocess every minute. On SIGINT or SIGTERM it lets running ones finish before exiting. Several servers can share the scheduler's cache.

Not ported: e-mail output, macros, callable strings, Command classes as `command()` arguments, Windows command lines and `CronExpressionTimezoneConverter`. Cron expressions are parsed by `HackCompat\Cron\CronExpression`.

## Long-running ticks

Packages can register process-local work through a `ticks` callback. `Ticks::register` accepts a named interval in milliseconds, optional jitter, a host filter, and startup and shutdown options. Queue workers and commands registered with `Console::longRunning` run these ticks. Each tick waits for the previous invocation to finish. SIGINT and SIGTERM stop new work, drain in-flight work, and run any configured shutdown ticks.

[Back to the documentation index](README.md)
