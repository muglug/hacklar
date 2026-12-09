# Queues and jobs

## Running workers

The CLI accepts `announce MESSAGE [DELAY_SECONDS]` to enqueue an example job and `queue:work --once` to process one eligible job. Omit `--once` to poll. Invoke these commands through the same compiled HHVM entry point used by the Makefile's migrate target. Jobs have a 60-second lease and up to three attempts. Handlers must tolerate repeated delivery. Exhausted jobs stay in the database. The example handler dispatches a typed event, publishes an announcement, and caches its text for one hour. Authenticated browsers can subscribe with `new EventSource('/events')`. The endpoint returns up to 100 records at a time and resumes from the browser's last event ID on reconnect.

Use `queue:failed` to list exhausted jobs after their lease expires and `queue:retry ID` to requeue one.

Workers support `queue:pause`, `queue:resume`, and `queue:restart` through the shared database. Restart asks long-running workers to exit after their current job. A process supervisor can then start workers running the new application version. `queue:work --stop-when-empty` drains available work, and `--max-jobs=N` exits after N deliveries. Use `--stop-when-empty-for=SECONDS` to exit on an idle poll after that interval has elapsed since the last completed delivery or worker start. Job registration accepts ordered middleware that can call the next handler or throw `ReleaseJob` with a delay. Register a queue observer to receive started, released, completed, cancelled and failed attempt events.

Use `queue:work --concurrency=4` for overlapping jobs and `--max-time=SECONDS` or `--max-jobs=N` to stop after in-flight work finishes. `--sleep=SECONDS` controls idle polling. Inspect exhausted deliveries with `queue:failed`, retry them with `queue:retry all`, or remove them with `queue:forget ID` and `queue:flush --hours=N`. Cloud failures are managed in the Cloud dashboard.

`queue:work --timeout=SECONDS --tries=N --backoff=SECONDS,...` sets fallback policy for jobs on that worker. Per-job settings take precedence. A zero timeout disables the deadline and zero tries allows unlimited attempts unless the job sets a retry window. Deadlines are cooperative in HHVM. Use the attempt's `pause()` or `check()` during long work. A timed-out attempt emits `JobTimedOut` and follows its retry policy. Set `fail_on_timeout` in the job policy to record the timeout as a terminal failure.

A running daemon stops after its in-flight work on SIGTERM or SIGINT and reports `WorkerStopReason::Interrupted`. Send SIGUSR2 to pause polling and SIGUSR1 to resume it. HHVM reserves SIGQUIT and SIGCONT, which Laravel uses, for itself. A paused worker sleeps for `--sleep` seconds between checks, or one second when the sleep is zero. Listeners receive `WorkerInterrupted`, `WorkerPausing`, and `WorkerResuming`.

`queue:retry ID...` accepts multiple delivery IDs. Use `queue:retry --queue=NAME` to retry every failed delivery on that lane. `queue:prune-failed --hours=N` removes records older than the cutoff and defaults to 24 hours. These commands accept the same connection and queue filters. `JobQueue::failedJobs()` provides typed lookup, counts, and retention operations for the selected lane. Artisan emits `JobRetryRequested` with the failed record before requeueing it.

`--rest=SECONDS` waits after each batch with a completed delivery. `--force` permits deliveries during maintenance and still respects paused queues. The daemon exits with status 12 after a batch or poll that exceeds `--memory`. The default is 128 MiB. Use `--memory=75%` for a percentage of the configured HHVM memory limit, or `--memory=0` to disable this worker limit.

`queue:work --once` uses the single-run worker path and sleeps once if it cannot reserve a job. Daemons emit `Looping` before polling available queues. A response listener can return `EventDecision::veto()` to skip the current poll.

CLI packages can resolve `Hacklar\WorkerEvents` to listen for worker startup, idle polling, lane pause and resume, and shutdown. `WorkerStopping` includes the reason, exit status, delivery count and last delivery time.

## Connections

Set `QUEUE_NAME` to choose the default queue. Pass `--queue=high,default` to a worker to check urgent work first, or use `--connection=redis` to select a connection explicitly. Packages can use `QueueConnections::add` in a `queue_connections` callback to register a named `Illuminate\Queue\Queue` driver factory and a connection-specific default lane. Select the name with `QUEUE_CONNECTION` or `--connection`. `announce` and `announce:bulk` accept a queue name. Configure `SQS_QUEUE_URLS` as a JSON mapping from logical names to queue URLs when using several SQS queues. `queue:pause` and `queue:resume` take a `CONNECTION:QUEUE` name (a bare name is a queue on the default connection) or `--all`, and `queue:restart` accepts `--connection` and `--queue` scopes. `queue:status` reports ready, delayed, reserved, and failed counts. `queue:clear [CONNECTION] --queue=NAMES` removes pending and delayed jobs from the selected SQL or Redis queues. On SQS the command requests a provider purge, which can also delete in-flight messages.

Set `REDIS_QUEUE_CONNECTIONS` to a JSON object mapping connection names to optional `url`, `prefix`, and default `queue` fields. For example, `{"reports":{"queue":"high","url":"redis://queue-host:6379/1"}}` gives the reports worker its own Redis endpoint and SQL outbox partition. Connections without a URL use the existing Redis settings. Their default prefix adds the connection name.

Keep named workers on distinct physical queues, using separate Redis namespaces or SQS queue URLs when they share a lane name. Named SQL connections have independent job partitions.

### Redis

Run migrations before starting a Redis worker. Direct dispatch goes to Redis. Jobs enqueued in SQL transactions enter the SQL outbox and a worker forwards committed rows. Both queue drivers support delays, leases, three delivery attempts, failed-job inspection, retries, and durable workflow resumption. Drain the old queue with its configured worker when changing drivers. Redis durability depends on the persistence and eviction settings of your Redis server.

### Amazon SQS and Laravel Cloud

Run migrations, set `QUEUE_CONNECTION=sqs`, and set `SQS_QUEUE_URL` to an existing queue. Configure `AWS_DEFAULT_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and optionally `AWS_SESSION_TOKEN`. `AWS_ENDPOINT_URL_SQS` overrides the regional endpoint for SQS-compatible services. The worker signs requests with AWS Signature Version 4.

Direct jobs go to SQS. Transactional jobs and delays beyond SQS's per-message limit use the SQL outbox. FIFO queues use the configured `SQS_MESSAGE_GROUP` (default `default`) and stage delayed jobs until due. Set `SQS_VISIBILITY_TIMEOUT` to cover a handler's runtime. Failed handlers get three delivery attempts before the SQL failed-job list takes over. Use `queue:failed` and `queue:retry ID` on the same queue connection. Every workflow continuation keeps the same logical run ID.

Set `SQS_OVERFLOW_ENABLED=1` to keep oversized message bodies in a shared cache for fifteen days. `SQS_OVERFLOW_STORE` accepts `database` (default) or `redis`. Run `queue:prune-payloads` periodically to remove expired SQL overflow data.

With `QUEUE_CONNECTION=cloud`, the application reads the connection and agent settings from `LARAVEL_CLOUD_MANAGED_QUEUES_CONFIG`. It signs SQS requests with the supplied credentials, resolves named queues, and inserts configured suffixes before `.fifo`. If the runtime agent is enabled, workers request messages and report results over its Unix socket. The event socket in `LARAVEL_CLOUD_LOG_SOCKET` receives queue activity and terminal failures. The worker sends the failed-job record before acknowledging the delivery. Use `queue:retry HTTPS_DASHBOARD_EXPORT_URL` to republish failed Hacklar jobs from an encrypted dashboard export. The export must belong to the configured queue, and `APP_KEY` or a previous key must decrypt it.

### Sync and discard

For local synchronous dispatch, set `QUEUE_CONNECTION=sync`. Ordinary jobs run before dispatch returns, including jobs dispatched with a delay. Jobs enqueued through a transaction run after commit and can start their own transaction. A rollback drops the callbacks. A workflow waiting for an external signal holds the synchronous caller open, so use a durable queue for interactive approvals. Set `QUEUE_CONNECTION=discard` to consume dispatches without running handlers or starting a worker.

## Dispatching

Resolve the bus dispatcher from the application container. Pass an async callable to `dispatchNow()` to keep its result type, or pass a job's `toQueuedCommand()` to `dispatchToQueue()` for a delivery ID. `dispatchSync()` runs a queued command through the existing job middleware and accepts an optional transaction.

The concrete dispatcher accepts mixed direct and queued commands in `bulk()`. It runs the direct commands in input order, then sends queued entries in batches by connection and queue. Each queued command keeps its payload and delay.

Use `dispatchAfterResponse()` to run a callable or queued command synchronously during termination. HTTP requests run these callbacks after the response is sent and application termination callbacks finish. Artisan drains them with the command's deferred work. The dispatcher reports failures and continues with subsequent commands. Outside a request or command, or when `withoutDispatchingAfterResponses()` is set, it runs the command immediately.

Use `JobQueue::pushMany` to dispatch a set of registered jobs, or `enqueueMany` to include the dispatch in a SQL transaction. Both return IDs in input order. Redis and SQS group transport requests. SQS reports mixed success with `QueueBatchFailure`, which identifies confirmed and rejected IDs. Jobs accepted by an earlier request can still run when a later request fails.

`JobQueue::debounce` accepts the triggering transaction, job name, grouping key, payload, quiet interval and an optional maximum wait. Workers discard superseded deliveries. The synchronous connection executes each delivery after commit. Set `SEARCH_DEBOUNCE_SECONDS` to coalesce repeated directory updates for one user.

Use `JobQueue::dispatchSync` to run one attempt in the calling process and receive its error. Pass an open SQL transaction to make it available as the job's `$transaction` (an `Illuminate\Queue\Jobs\Job`). The handler can read uncommitted rows through that transaction and its writes roll back with the caller.

## Job policies and middleware

Set `tries`, `backoff`, `retry_for`, `max_errors`, and `timeout_ms` per job. `JobQueue::register` takes static options. `manage` can resolve options from the payload at delivery and passes the `Illuminate\Queue\Jobs\Job` to its middleware and handler. Use the job's `check` or `pause` for cooperative deadlines. `ReleaseJob` or `$job->release()` schedules another attempt, `DeleteJob` or `$job->delete()` acknowledges the delivery, and `$job->fail()` or a `ManuallyFailedException` ends retries. An optional failure callback receives the terminal error. The job observer includes the attempt number, connection, and queue. Laravel's `Illuminate\Queue\Middleware` classes (`WithoutOverlapping`, `RateLimited`, `ThrottlesExceptions`, `Skip`, `Release`, `FailOnException` and the others) become job middleware through `HackCompat\Queue\Middleware::wrap`; `WithoutOverlapping` locks through the container's cache repository to coordinate jobs sharing a key. Tests can use `JobQueue::attempt` to inspect the outcome of one handler invocation without publishing to a queue.

A job class that implements `HackCompat\Queue\Codable` gets a generated codec trait from `bin/job-codecs`, which stores its constructor-promoted parameters as typed JSON and rebuilds the job by calling its constructor; HHVM's `unserialize()` is not used. Parameters may be scalars, nullable types, vecs, dicts, keysets, tuples, closed shapes, enums, generated models, vecs of models and other `Codable` classes; any other type is a generator error. Register the job with `JobQueue::manageTyped(SendInvoice::jobCodec(), $handler)` and dispatch `toQueuedCommand()`. Models are stored as primary keys, including composite keys, with the names of loaded relationships, through the model's `jobModel()`. The worker restores attached models from the primary before typed middleware and the handler run, then reloads saved relation paths through their generated labels. A vec of models drops deleted models, loads roots in batches, and restores the relation paths shared by the original models. A missing model fails the job, or deletes it when the class has the `DeleteWhenMissingModels` attribute. A mistyped payload throws `InvalidPayloadException`. A synchronous dispatch uses the caller's transaction when supplied.

Missing required models and invalid payloads fail permanently by default. Set `fail_when_missing_models` to `false` to acknowledge a delivery. The delivery then stops its chain without calling a catch callback, or counts as a success in its batch so the other jobs can finish. The typed failure hook needs a hydrated model. Database lookup errors follow the job's retry policy.

## Chains and batches

Chains and batches follow Laravel's `Illuminate\Bus`. Jobs are bus commands, `Hacklar\QueuedCommand` (for example from a job's `toQueuedCommand()`), which use the `Queueable` and `Batchable` traits. A command that carries a chain or a batch ID is queued as the envelope job `bus.queued`. The worker unwraps it and runs the job. After the job succeeds or deletes itself, the worker dispatches the next job in the chain and records the batch success, as Laravel's `CallQueuedHandler` does. A final failure records the batch failure and runs the chain's catch callbacks. A job skipped for missing models counts as a batch success and stops its chain.

Start a chain with `Dispatcher::chain(vec[...])->dispatch()`. Set its connection, queue, delay, and catch callbacks on the `Illuminate\Foundation\Bus\PendingChain`. A job in a chain keeps its own connection and queue. Otherwise it uses the chain's. A managed job can call `JobAttempt::prependToChain()` or `appendToChain()` while it runs. The worker dispatches the change when the job completes.

Create a batch with `Dispatcher::batch(vec[...])`, configure the `PendingBatch` with `name`, `onConnection`, `onQueue`, `allowFailures`, and the `before`, `progress`, `then`, `catch`, and `finally` callbacks, then call `dispatch()`. A batch's jobs go to the batch's connection and queue (or the defaults) instead of their own, as in Laravel. A `vec` of jobs inside a batch is a chain that runs inside the batch. A `PendingBatch` inside a chain or a batch becomes a `ChainedBatch` job, which dispatches the batch when the chain reaches it and dispatches the rest of the chain once the batch finishes.

Laravel serializes the callback closures. Hack cannot serialize closures, so each callback is a name. Register it with `HackCompat\Bus\BatchCallbacks::register()`, or `registerChainCatch()` for a chain catch callback, in every process that dispatches or works batches. Batch options are stored as JSON.

Bind an `Illuminate\Bus\BatchRepository` in the container, normally a `DatabaseBatchRepository` over Laravel's `job_batches` table (example migration `052_job_batches`). Bind a `HackCompat\Bus\BatchEvents` holder to receive `BatchDispatched`, `BatchStarted`, `BatchFinished`, and `BatchCanceled`. The example app binds both in `bindBatches()`. Use `Dispatcher::findBatch($id)` or the repository to inspect a batch. A batch job reaches its batch through `JobAttempt::batch()` or `QueuedCommand::batch()`, and can `add()` jobs to the batch or `cancel()` it. As in Laravel, a cancelled batch does not skip its remaining jobs by itself. Each job checks `cancelled()`.

`queue:prune-batches [--hours=N] [--unfinished=N] [--cancelled=N]` and `queue:retry-batch ID...` are Laravel's commands. `queue:retry-batch` retries each failed job of the batch on the batch's connection and queue. The example CLI adds `queue:batch MESSAGE...`, `queue:batch-add ID MESSAGE...`, `queue:chain [MESSAGE...] [--members=JSON]`, `queue:batch-status ID`, and `queue:batch-cancel ID` around `announce` jobs.

The database queue claims jobs that become available in the same second in random-ID order, not insertion order. So the jobs of a batch can run in any order.

## Pausing queues

Resolve `Illuminate\Queue\QueueManager` to pause a lane permanently with `pause()` or temporarily with `pauseFor()`. `getPausedQueues()` filters the supplied lanes in order. Use `pauseAll()` and `resumeAll()` to change the global pause, while individual pauses keep their own state. The commands accept a `connection:queue` argument, the existing queue and connection flags, or `--all`. With no arguments they still change the global pause. Listen to changes through `Hacklar\QueuePauseEvents`.

## Queue events

The worker dispatches typed queue delivery events through `Hacklar\WorkerEvents`. An idle poll emits `JobPopping`. A claimed delivery can emit processing, release, failure, and attempt events as it settles. Each event identifies the connection, and delivery events carry the job ID, registered name, queue, and attempt count. Pass the worker event dispatcher to `JobQueue::workOne()` to observe a standalone poll.

Resolve `Hacklar\WorkerEvents` from the application to observe synchronous jobs as well. The sync connection and queued commands run by `dispatchSync()` or `dispatchAfterResponse()` emit processing, outcome, and attempt events without polling. A job enqueued on the sync connection inside a transaction emits its events when it runs after commit. Standalone queues can share the dispatcher with `withDeliveryEvents()`.

Durable job dispatch emits `JobQueueing` before the storage or transport attempt and `JobQueued` after acceptance. A transactional SQL or outbox enqueue emits `JobQueued` when the outer transaction commits. Both events expose the job name, delay, and original payload. The `payload()` accessor decodes JSON and returns the original bytes for opaque payloads.

## Testing

Use `QueueFake` (as `fakeQueue()` in `tests/support/FeatureTest.hack` does) to capture dispatches from an HTTP test, or construct `Testing\FakeQueue` for a job queue directly. Use the optional name filters to leave selected jobs live. Dispatches made in a transaction appear after commit, with their original delay recorded in seconds. The fake unwraps the bus envelope. It records a chained job with its chain's jobs under `chain`, and a batched job with its `batch_id`.

[Back to the documentation index](README.md)
