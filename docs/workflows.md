# Durable workflows

The approval example registers a durable workflow. Run `workflow:start MESSAGE`, save the printed ID, and leave a queue worker running. Submit `workflow:signal ID DECISION` to resume approval. The worker replays the handler after suspension or restart. Named steps reuse their saved string result, timers preserve their original deadline, and a named signal keeps its first value. Perform database effects through the step's transaction. External effects require their own idempotency keys since an external service cannot participate in that transaction.

## Starting and inspecting runs

Pass an idempotency key to `workflow:start MESSAGE [IDEMPOTENCY_KEY]` to get the same run ID after a repeated start. Run creation and queue dispatch commit together. Inspect progress with `workflow:show ID` or `workflow:list [LIMIT]`. `workflow:cancel ID` stops a queued or waiting run. A running handler observes cancellation at its next checkpoint.

Use `workflow:start MESSAGE --unique=KEY` or `JobQueue::startUnique` to share a run while it remains active. The key is freed when the run completes, fails, or is cancelled. The API returns the run ID and an `existing` flag. Unique keys are shared by the queues using the same workflow database.

Workflow starts accept attributes such as `--attribute=tenant=acme`. An idempotent start preserves the original run and its labels. Workflows can update a label with `Workflow::attribute`. Publishing a matching signal or inbox message wakes a suspended run on the next poll of its queue. `workflow:show ID` lists attributes and the active wait conditions. `workflow:list` accepts attribute, status, and name filters.

`workflow:show` includes a retained input and the result returned by a `workflowResult` handler. `workflow:start --purge-when-finished` clears input, output, and checkpoint and inbox contents when a run finishes. Use `workflow:cancel ID --reason=TEXT` to record a reason. Use `workflow:retry ID` on its original queue to retry a failed run. The worker gives failed steps a fresh attempt budget and keeps completed results and external idempotency keys. The new delivery has a separate identity, so an earlier delivery cannot advance the retried run. `workflow:show` includes the retry count and step summaries. `workflow:recover` requeues stranded runnable workflows. For external transport it waits a grace period before restaging a message. `waitWithin` keeps a one-shot signal timeout stable across replays. Use `parallel` with `externalStep` to overlap independent asynchronous calls and reuse each branch's checkpoint. The external callback receives a stable idempotency key.

Run `workflow:prune --hours=24` to remove old terminal runs, their attributes, tracked checkpoints, and inbox messages. A retained run ID suppresses work redelivered by an external queue.

## Steps and retries

`Workflow::retryStep` records each attempt, applies configurable backoff and suspends the run between attempts. The callback receives an idempotency key, attempt number and optional deadline. A timeout rejects the attempt's writes when control returns to the worker. External operations can use the supplied deadline for their own timeouts. Throw `RetryAfter` to choose the next delay or `PermanentStepFailure` to stop retrying that step.

## Signals, inboxes and tokens

Workflow inboxes accept multiple ordered messages, including messages that arrive before a worker reaches its wait. Use `workflow:deliver ID INBOX MESSAGE_ID CONTENTS` and read with `$flow->inbox($name)->next()`, retaining the inbox object between reads. Reusing a message ID with the same contents is idempotent. Each replay starts at the first message. `nextWithin($seconds)` returns null when the deadline passes and records that outcome for replay. A later read can still consume the message. For an external one-shot callback, generate a time-limited link with `workflow:resume-url ID SIGNAL TTL_SECONDS` and POST JSON containing a string `value`. The signature binds the run and signal. Treat the URL as a bearer credential. The first accepted value wins across retries.

Use a named token to resume a workflow by an application identifier such as `expenses.42.decision`. At most one active run in the workflow database owns a token. Pass the token in the `tokens` argument to `JobQueue::startWorkflow` to accept messages before the handler reaches its wait. `Workflow::waitForToken` reads the first value. `Workflow::tokenInbox($token)` provides ordered `next()` and `nextWithin()` reads. Use `waitForTokenWithin` for a one-shot deadline based on when the value reaches the store. Successful reads and timeouts replay on retry. An unpurged failed run keeps its values and can reclaim the token on a later wait. Completed and cancelled runs release their tokens and discard buffered values.

Try `workflow:start-token TOKEN MESSAGE` followed by `workflow:resume-token TOKEN VALUE [MESSAGE_ID]`. The resume result reports `queued`, `due`, or `not_found`. Supply a message ID when retrying the same delivery. `workflow:waiting-token TOKEN` returns the current waiting run ID or `null`. Applications can call `JobQueue::resumeWorkflow` and `waitingWorkflow` directly. Pass an open transaction on the workflow database to start or resume work as part of the same commit. Use `Workflow::resumeToken($name)` to derive a stable token scoped to a run.

Authorize callers before accepting a named token. `workflow:token-url TOKEN VALUE TTL_SECONDS` creates a signed callback bound to the current run and the exact response. POST JSON with the matching string `value`. Repeating a callback with the same signature records one delivery, and a callback issued to an earlier owner cannot resume a run that later claims the same name.

Use `workflow:webhook-url TOKEN TTL_SECONDS` when an external service supplies the response. POST a JSON document of up to 1 MiB. A request with a valid signature delivers the original JSON to the run named by the URL and returns 202. A malformed document returns 400. Build the same callback from a running workflow with `WorkflowWebhook::url`, passing the run ID, token, and absolute expiry. Treat the signed URL as a bearer credential. Each successful POST appends one message.

Use `TypedWorkflowToken<Decision>` when the workflow and its producer share a Hack payload type. Claim the token by passing its `name()` in the start options. Call `resume($queue, $decision)` to deliver a value and `waitForTypedToken` or `typedTokenInbox` to receive it. A timed typed wait returns `null` on timeout or a shape with a `value` field for a delivered payload, including a nullable value. Types must be runtime-enforceable and round-trip through JSON.

## Events and leases

Register terminal listeners through the `workflow_events` package callback or the queue’s `WorkflowEvents` instance. Completion, permanent failure, and cancellation each have a typed event. Register a workflow-specific failure hook with `onWorkflowFailed` or as the final argument to `workflowResult`. The hook runs before the failure event. Pass a `WorkContext` to `startWorkflow` to preserve it across attempts and deliver it to listeners. Purge-on-finish clears the stored context. Terminal listeners run in the process that commits the transition.

Workers renew each workflow advance’s lease while asynchronous work runs. The checkpoint writes and terminal transition verify ownership in their SQL transactions. A worker that loses the lease reschedules the delivery so a current owner can continue from the last saved step.

## Workflow database

The default `WORKFLOW_STORE=database` commits workflow state and queued advances on the application's database connection. To give workflow state its own database, configure the same store on web and CLI processes and queue workers using that store.

```dotenv
WORKFLOW_STORE=sql
WORKFLOW_STORE_NAME=reviews
DB_WORKFLOW_CONNECTION=sqlite
DB_WORKFLOW_DATABASE=example/workflows.sqlite
```

Use a separate MySQL schema with `DB_WORKFLOW_CONNECTION=mysql`. Set `DB_WORKFLOW_HOST`, `DB_WORKFLOW_PORT`, `DB_WORKFLOW_USERNAME`, and `DB_WORKFLOW_PASSWORD` when the workflow connection differs from the application's. Run `make migrate` to install migration 049 on the application database and the workflow schema on the selected database. Use distinct worker lanes when different stores share a Redis or SQS deployment.

A start, retry, or wake commits its delivery intent with workflow state. A worker relays the intent to its queue and records a receipt with the delivery so a retry after an interrupted handoff reuses that delivery. `workflow:recover` can create a fresh delivery when the original was lost after handoff. Pruning clears workflow history and pending intents. Workers discard any previously published delivery for the retired run.

`JobQueue::withWorkflowStore($db, $name)` also accepts an already-open workflow database. Tests can pass one migrated SQLite `:memory:` connection to all local workflow clients. Transactions supplied to workflow starts and resumes must come from the configured workflow database. `Workflow::step` and `retryStep` use that database for SQL writes and their checkpoints. Use `externalStep` with its stable idempotency key to coordinate writes to another service or database. Send ordinary jobs and workflow starts in separate batches when they use separate databases.

## Custom workflow drivers

Implement `Hacklar\WorkflowDriver` to store workflow runs, leases, checkpoints, tokens, and pending advances in your own backend. Attach the instance to a queue with `JobQueue::withWorkflowDriver($driver, $name)`. A package can register it through `QueueConnections::addWorkflowDriver($name, $driver)` in `queue_connections` and select it with `WORKFLOW_STORE=<name>`. Producers and workers use the same name and backing store.

`MemoryWorkflowDriver` stores all workflow state in the process. Share one instance between local producers and workers. A worker-backed queue delivers the advances, with the same receipt handling as the separate SQL store. Use a persistent driver when producers and workers run in different processes.

Use `Workflow::valueStep` for a replayable callback that returns a string, and `retryValueStep` for a value step with a retry budget. `externalStep` passes a stable idempotency key to its callback. Portable handlers also support timers, parallel work, attributes, signals, and ordered token inboxes. Use a SQL workflow store for callbacks that need a SQL transaction to commit application writes with a checkpoint. Dispatch non-SQL workflows directly through the worker queue.

## Testing

`Testing\WorkflowRun::start($name, $payload, $register)` registers a handler on an isolated memory driver and advances it until it suspends or settles. Use `await using` for the run handle. Call `travel($seconds)` to change its frozen clock and `advance()` to run the next due turn. `resume($token, $value)` delivers a value to the test run and advances it when ready. Use `assertStatus`, `assertOutput`, `assertWaitingFor`, or `snapshot()` to inspect the result. The helper needs no migrations or worker.

Pass `shape('steps' => dict['charge' => 'fixture receipt'])` to replace named portable step results. A stub records zero attempts. Use `assertStepRan`, `assertStepNotRan`, `assertStepTries`, and `assertRetrying` to check execution and retries. `steps()` returns step results and errors for the run.

Attach `Testing\FakeWorkflows` to a queue to capture workflow starts from your application. Committed starts are available through `starts`, `assertStarted`, and `assertStartedTimes`. Use its `only` and `except` filters to let selected workflows use their configured stores during the test.

[Back to the documentation index](README.md)
