# Other services

## Concurrent tasks

Use `Tasks::run($tasks, $limit)` for independent asynchronous operations within a request or worker. Pass a dictionary of closures that return awaitables. The concurrency limit applies when each closure starts, results keep their original keys, and the group waits for started work to settle before propagating an exception. Use `Tasks::first` to race tasks or `Tasks::timeout` to set a deadline. A task can pause through its `TaskContext` or check for cancellation before starting another operation. Use the persistent queue for work that must survive the request.

## Processes

Resolve `ProcessRunner` from application services to execute an argument vector. The result contains stdout, stderr, the exit code, and a timeout flag. Options include the working directory, environment overrides, stdin, a millisecond timeout, and an output callback. `Processes::start` returns a handle for signalling a running child and awaiting its result. `FakeProcesses` captures argument vectors and supplies test results without launching a child. The nonblocking pipe handling follows the [Ted Huffman image converter](https://github.com/muglug/tedhuffman.com/blob/HEAD/src/Support.hack).

Use `waitUntil($matches, $timeoutMs)` to wait for a process to report readiness. The predicate receives the stream and its captured output, including text written before you began waiting. Use `stop($graceMs)` to send TERM, give the process time to clean up, and escalate if it stays alive. The call returns the process result and its final output.

## Feature flags and lotteries

The `feature:set NAME on|off [SCOPE]` and `feature:get NAME [SCOPE]` commands manage persistent global flags and per-scope overrides.

Scoped feature flags can store JSON values and register resolvers. Use `feature:value` to inspect a value and `feature:forget` to clear a stored decision. `Lottery` supports fractional odds and an injectable draw for deterministic tests.

## Clock

Resolve `Clock` from application services for timezone-aware immutable dates. Set `APP_TIMEZONE` to choose the application timezone. Tests can supply a clock with a frozen Unix timestamp and explicitly advance it.

[Back to the documentation index](README.md)
