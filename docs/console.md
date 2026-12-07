# Console commands and scheduling

## Commands

Register application CLI commands with `Console::command` in `App\commands`. The registry supplies help and checks positional argument counts.

Pass a compiled command route file to `withCommands()` or the `commands` option in `withRouting()`. The file's callback receives the console registry and the service container after provider boot. The example registers `key:generate` in `example/routes/console.hack`.

The CLI uses HSL request handles for stdin, stdout, and stderr. Register a command with `Console::interactive` to receive a `ConsoleIO`. Await `ask`, `choice`, or `confirm` for prompts. Use `select` and `multiSelect` for numbered menus with typed values, labels, and optional hints. Piped input and `-n` use prompt defaults. Commands that process piped data directly can await `readLine` until EOF. Use `line` or `out` for normal output and `error` for diagnostics. Use `progressEach` for collections, `progress` for manual updates, or `spin` for work with no known total. Piped output receives only the final progress message. `-q` suppresses normal output and `-v` through `-vvv` enable increasing verbosity. Tests can inject HSL memory handles.

Await `ConsoleIO::secret` for input that should stay hidden. Its optional default stays hidden too. Interactive prompts use the HSL stdin handle and require a POSIX shell and `stty` to control and restore terminal echo. In unattended mode the prompt uses its default or exits with a usage error.

Use `help COMMAND` or `COMMAND --help` for command usage. Register switches and valued options with `Console::options`. The worker accepts combined switches, for example `queue:work --stop-when-empty --max-jobs 100`.

Use `ConsoleIO::deferred()` to queue in-process work or event dispatch from a command. The command drains those callbacks before returning its exit status.

Subscribe through the console application's `events()` dispatcher to receive `CommandStarting` and `CommandFinished` for registered commands. Both carry the command name, original arguments and configured output. Completion reports the exit status after deferred output drains.

## Scaffolding

Generate an application job with `bin/scaffold job SendInvoice` or a console command with `bin/scaffold command ImportPeople`. The CLI equivalents are `make:job CLASS` and `make:command CLASS`. Edit the generated handler and rebuild HHBC. Its registration lives in a generated manifest so a worker can resolve a new job in authoritative mode. After adding or removing classes manually, run `bin/scaffold --refresh`.

## Testing commands

`Testing\ConsoleCommand::run` executes the same command registry in process. Pass an argument vector and optional scripted input. The result captures stdout and stderr separately and supports exit-code and output assertions. Scripted secrets use HSL memory handles so tests can supply input without a terminal.

## Scheduling

Run `schedule:run` from cron once a minute to evaluate the example hourly announcement.

Scheduling runs on each invocation by default. Set `on_one_server` for callback schedules, or the final `oneServer` argument for queued schedules, to opt into a persistent interval claim. That claim advances in the same transaction that enqueues the job. A missed interval is skipped when the scheduler returns.

Register interval and calendar jobs with `SchedulePlan::every` and `SchedulePlan::cron`. A five-field expression accepts lists, ranges, steps, and weekday and month names. Supply an IANA time zone and an optional predicate. Run `schedule:list` to inspect the plan and `schedule:run` to run due tasks. Register foreground callbacks with `call`, console commands with `command`, and external argument vectors with `program`. They run in registration order and accept an interval in seconds or a cron expression. Set `overlap_ttl` to a lease longer than the maximum task duration.

Use `before`, `after`, `after_result`, `on_success`, and `on_failure` hooks for individual tasks. Subscribe through `SchedulePlan::events()` for lifecycle notifications across the plan. `tickReport` collects task outcomes, elapsed times, process output, and failures while continuing through the remaining due tasks. `schedule:run` exits with status 1 when a task or hook fails.

Set `SCHEDULE_CONCURRENT=true` to start independent due tasks concurrently. A task marked `blocking` finishes before later registrations start. Reports retain the schedule's registration order.

When a sub-minute task is due, `schedule:run` continues checking those tasks until the end of the current minute. `schedule:interrupt` asks active schedulers to stop after the current tick. Run `schedule:work` for a foreground scheduler that checks due tasks each second. `schedule:work --once` runs a single tick. Multiple schedulers can share the migrated database.

## Long-running ticks

Packages can register process-local work through a `ticks` callback. `Ticks::register` accepts a named interval in milliseconds, optional jitter, a host filter, and startup and shutdown options. Queue workers and commands registered with `Console::longRunning` run these ticks. Each tick waits for the previous invocation to finish. SIGINT and SIGTERM stop new work, drain in-flight work, and run any configured shutdown ticks.

[Back to the documentation index](README.md)
