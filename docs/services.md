# Other services

## Concurrent tasks

Use `Tasks::run($tasks, $limit)` for independent asynchronous operations within a request or worker. Pass a dictionary of closures that return awaitables. The concurrency limit applies when each closure starts, results keep their original keys, and the group waits for started work to settle before propagating an exception. Use `Tasks::first` to race tasks or `Tasks::timeout` to set a deadline. A task can pause through its `TaskContext` or check for cancellation before starting another operation. Use the persistent queue for work that must survive the request.

## Processes

Resolve `Illuminate\Process\Factory` from application services, as Laravel's `Process` facade does. A string command runs through `/bin/sh -c`; a list of arguments runs directly, each argument quoted. Configure a pending process with `path`, `env` (a null value unsets a variable), `input`, `timeout` and `idleTimeout` (seconds, fractions allowed), `forever` and `quietly`, then `await` its `run()` for an `Illuminate\Contracts\Process\ProcessResult` (`successful`, `exitCode`, `output`, `errorOutput`, `throw`). A timed-out run throws `ProcessTimedOutException` (or `ProcessIdleTimedOutException`). `start()` returns an invoked process with `id`, `signal`, `running`, `output`, `latestOutput`, and awaitable `wait`, `waitUntil` and `stop`. `pool`, `concurrently` and `pipe` take Laravel's builder callbacks. In tests, `fake()` takes a callback or handlers by command pattern (results, output, exit codes, `describe()` lifecycles, `sequence()`s or exceptions), and `assertRan` and the other assertions match a command or a callback. The nonblocking pipe handling follows the [Ted Huffman image converter](https://github.com/muglug/tedhuffman.com/blob/HEAD/src/Support.hack).

Use `waitUntil($callback)` to wait for a process to report readiness: the callback receives each new chunk with its stream (`out` or `err`) and returns true when the process is ready, which leaves it running. Use `stop($seconds, $signal)` to send TERM, give the process time to clean up, and then send `$signal` (KILL by default); it returns the exit code.

## Feature flags and lotteries

The `feature:set NAME on|off [SCOPE]` and `feature:get NAME [SCOPE]` commands manage persistent global flags and per-scope overrides.

Scoped feature flags can store JSON values and register resolvers. Use `feature:value` to inspect a value and `feature:forget` to clear a stored decision. `Lottery` supports fractional odds and an injectable draw for deterministic tests.

## Clock

Resolve `Clock` from application services for timezone-aware immutable dates. Set `APP_TIMEZONE` to choose the application timezone. Tests can supply a clock with a frozen Unix timestamp and explicitly advance it.

[Back to the documentation index](README.md)
