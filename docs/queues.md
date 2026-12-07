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

Set `QUEUE_NAME` to choose the default queue. Pass `--queue=high,default` to a worker to check urgent work first, or use `--connection=redis` to select a connection explicitly. Packages can use `QueueConnections::add` in a `queue_connections` callback to register a named `QueueTransport` factory and a connection-specific default lane. Select the name with `QUEUE_CONNECTION` or `--connection`. `announce` and `announce:bulk` accept a queue name. Configure `SQS_QUEUE_URLS` as a JSON mapping from logical names to queue URLs when using several SQS queues. `queue:pause`, `queue:resume`, and `queue:restart` accept an optional queue scope. `queue:status` reports ready, delayed, reserved, and failed counts. `queue:clear` removes pending and delayed jobs from the selected SQL or Redis queue. On SQS the command requests a provider purge, which can also delete in-flight messages.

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

Resolve the bus dispatcher from the application container. Pass an async callable to `dispatchNow()` to keep its result type, or pass a named payload from `TypedJob::command()` to `dispatchToQueue()` for a delivery ID. `dispatchSync()` runs a queued command through the existing job middleware and accepts an optional transaction.

The concrete dispatcher accepts mixed direct and queued commands in `bulk()`. It runs the direct commands in input order, then sends queued entries in batches by connection and queue. Each queued command keeps its payload and delay.

Use `dispatchAfterResponse()` to run a callable or queued command synchronously during termination. HTTP requests run these callbacks after the response is sent and application termination callbacks finish. Artisan drains them with the command's deferred work. The dispatcher reports failures and continues with subsequent commands. Outside a request or command, or when `withoutDispatchingAfterResponses()` is set, it runs the command immediately.

Use `JobQueue::pushMany` to dispatch a set of registered jobs, or `enqueueMany` to include the dispatch in a SQL transaction. Both return IDs in input order. Redis and SQS group transport requests. SQS reports mixed success with `QueueBatchFailure`, which identifies confirmed and rejected IDs. Jobs accepted by an earlier request can still run when a later request fails.

`JobQueue::debounce` accepts the triggering transaction, job name, grouping key, payload, quiet interval and an optional maximum wait. Workers discard superseded deliveries. The synchronous connection executes each delivery after commit. Set `SEARCH_DEBOUNCE_SECONDS` to coalesce repeated directory updates for one user.

Use `JobQueue::dispatchSync` to run one attempt in the calling process and receive its error. Pass an open SQL transaction to make it available as `JobAttempt::$transaction`. The handler can read uncommitted rows through that transaction and its writes roll back with the caller.

## Job policies and middleware

Set `tries`, `backoff`, `retry_for`, `max_errors`, and `timeout_ms` per job. `JobQueue::register` takes static options. `manage` can resolve options from the payload at delivery and passes a `JobAttempt` to its middleware and handler. Use `JobAttempt::check` or `pause` for cooperative deadlines. `ReleaseJob` schedules another attempt, `DeleteJob` acknowledges the delivery, and `FailJob` ends retries. An optional failure callback receives the terminal error. The job observer includes the attempt number, connection, and queue. Use `JobLocks::withoutOverlapping` with SQL or Redis to coordinate jobs sharing a key. Tests can use `JobQueue::attempt` to inspect the outcome of one handler invocation without publishing to a queue.

For a job that needs a current model, build a `TypedJob` with a generated model's codec, such as `Users::jobModel()->required()`, and register its handler with `JobQueue::manageTyped`. `TypedJob::push`, `enqueue`, and `entry` store primary keys, including composite keys, and the names of loaded relationships. The worker restores attached models from the primary before typed middleware and the handler run, then reloads saved relation paths through their generated labels. Pass `false` to the codec method to omit relations. Use `optional()` for a nullable field and `many()` for an ordered list that drops deleted models, loads roots in batches, and restores the relation paths shared by the original models. Compose these in a `JobPayload` when the job also needs other input. A synchronous dispatch uses the caller's transaction when supplied. For handlers that accept row shapes, call `asRows($rowKey, $toRow)` on the codec before choosing `required()`, `optional()`, or `many()`.

Missing required models and invalid payloads fail permanently by default. Set `fail_when_missing_models` to `false` to acknowledge a delivery, stop a chain without calling its success or catch callback, or skip a batch member so the other members can finish. The typed failure hook needs a hydrated model. Database lookup errors follow the job's retry policy.

## Chains and batches

Use `JobQueue::groups()->dispatch($mode, $entries)` to send a chain or batch of registered jobs. Each entry supplies a name and a payload. A chain releases its next job in the transaction that records the preceding completion. A batch makes all items eligible together. The CLI example `queue:group chain first second` prints an ID for `queue:progress ID` and `queue:cancel ID`. Progress records the number of completed items and items whose latest attempt failed. A successful retry clears that item's error. Cancellation skips pending work and lets handlers already running finish. Handlers still follow the queue's at-least-once delivery contract.

Append work to an active chain or batch with `JobGroups::append`. New groups stop pending work after a terminal failure by default. Set `allow_failures` on a batch to let its other items finish, and provide optional `catch` and `finally` entries as registered jobs. Successful groups can queue a completion job. The worker stages callbacks in the transaction that records the corresponding group transition. Use `JobGroups::failures` to list failed item positions, names, and exception types. `queue:prune-batches --hours=N` removes finished group records and their stored items after the retention interval.

Chains and batches can span lanes and durable connections that share the same SQL database for group state. Open the queues from the same `QueueConnections` registry when using multiple connections. Set `connection` and `queue` on a `GroupEntry` to route that member. A group can set the same fields as defaults in `JobGroupOptions`. A member's lane takes precedence, followed by the group's explicit lane on the same connection, the job policy's `queue`, and the destination's default lane. Each member keeps its resolved route through retries. Appended jobs resolve their routes when added. Completion, catch, and finally jobs default to the originating queue and can specify their own routes.

Each chain or batch member uses its own policy, including its retry budget, delay, and deadline. Its handler and failure hook receive the member’s name, payload, and physical attempt number. SQL starts the retry window when the member is staged.

The example CLI accepts `queue:group chain "first message" --members='[{"message":"second message","queue":"reports"}]'`. `queue:append` accepts the same `--members` list. For append and retry, select the group's originating connection and lane with `--connection` and `--queue`.

Run `queue:retry-batch ID` with the original queue and connection to retry failed members of an uncancelled batch created with `allow_failures`. Completed items and nested workflow checkpoints are preserved. A new settlement can enqueue `finally` again, while the catch callback is dispatched once per batch.

Inside a managed batch member, use `JobAttempt::batchId` to identify the batch. Use `addToBatch` for jobs, `addStepsToBatch` for jobs and nested chains, or `cancelBatch` to skip the remaining work. The worker applies these changes in the transaction that records completion. If the same attempt adds steps and cancels the batch, the added steps count toward progress and remain dormant.

Use `JobGroups::dispatchPlan` with a `JobGroupPlan` to put a batch inside a chain or a chain inside a batch. Each plan step is `shape('job' => $entry)` for a registered job or `shape('group' => $childPlan)` for a nested plan. A batch starts its branches together. Its progress counts the jobs in each chain branch and counts each nested batch as a single step. A job in a branch sees the nearest enclosing batch through `JobAttempt::batchId`.

Use `JobGroups::appendSteps` to add jobs or nested plans to an open group. It accepts an optional transaction. Managed chain jobs can read `JobAttempt::chainId` and call `prependToChain` to run steps immediately after the current job or `appendToChain` to put them at the end. Each call preserves the order of its steps. When a job prepends more than once, its most recent call runs first. A direct batch member can use these methods to start a new chain branch in the same batch. Added steps use the group's stored routing defaults and are committed with the successful attempt.

A managed standalone job can also prepend or append steps. When the job succeeds or explicitly deletes itself, the worker starts a chain on its current connection and lane. An entry can override that route. Release and failure discard the requested steps for that attempt. With Redis and SQS, the worker records the continuation in SQL before acknowledging the source delivery. If the broker redelivers a source with a recorded continuation, the worker acknowledges it without starting another chain.

When a child finishes, the parent waits for its completion callbacks to succeed or exhaust their own job policies. Nested callbacks can run on separate lanes. If a branch in an allowed-failure batch fails, `retryFailed` restarts the failed job on its stored route and releases the rest of that branch after the retry succeeds. A default missing-model skip stops just that branch. Discover child IDs with `JobGroups::children` or `queue:children ID`. Use `Testing\FakeQueue::plans` to assert on nested dispatches.

## Pausing queues

Resolve `Illuminate\Queue\QueueManager` to pause a lane permanently with `pause()` or temporarily with `pauseFor()`. `getPausedQueues()` filters the supplied lanes in order. Use `pauseAll()` and `resumeAll()` to change the global pause, while individual pauses keep their own state. The commands accept a `connection:queue` argument, the existing queue and connection flags, or `--all`. With no arguments they still change the global pause. Listen to changes through `Hacklar\QueuePauseEvents`.

## Queue events

The worker dispatches typed queue delivery events through `Hacklar\WorkerEvents`. An idle poll emits `JobPopping`. A claimed delivery can emit processing, release, failure, and attempt events as it settles. Each event identifies the connection, and delivery events carry the job ID, registered name, queue, and attempt count. Pass the worker event dispatcher to `JobQueue::workOne()` to observe a standalone poll.

Resolve `Hacklar\WorkerEvents` from the application to observe synchronous jobs as well. The sync connection and queued commands run by `dispatchSync()` or `dispatchAfterResponse()` emit processing, outcome, and attempt events without polling. A job enqueued on the sync connection inside a transaction emits its events when it runs after commit. Standalone queues can share the dispatcher with `withDeliveryEvents()`.

Durable job dispatch emits `JobQueueing` before the storage or transport attempt and `JobQueued` after acceptance. A transactional SQL or outbox enqueue emits `JobQueued` when the outer transaction commits. Both events expose the job name, delay, and original payload. The `payload()` accessor decodes JSON and returns the original bytes for opaque payloads.

## Testing

Use `Testing\Client::fakeQueue` to capture dispatches from an HTTP test, or construct `Testing\FakeQueue` for a job queue directly. Use the optional name filters to leave selected jobs live. Dispatches made in a transaction appear after commit, with their original delay recorded in seconds. The fake captures a chain by its first job and records batches separately.

[Back to the documentation index](README.md)
