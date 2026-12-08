namespace Hacklar;

// The handler, middleware and option types of jobs a JobQueue runs. Each
// handler takes the Illuminate\Queue\Jobs\Job attempt it runs.
type JobOptions = shape(
    ?'tries' => int,
    ?'backoff' => vec<int>,
    ?'timeout_ms' => int,
    ?'retry_for' => int,
    ?'max_errors' => int,
    ?'fail_when_missing_models' => bool,
    ?'fail_on_timeout' => bool,
    ?'queue' => string,
);

type JobFailedHandler = (function(
    \Illuminate\Queue\Jobs\Job,
    string,
    \Throwable,
): Awaitable<void>);
type ManagedJobHandler = (function(
    \Illuminate\Queue\Jobs\Job,
    string,
): Awaitable<void>);
type JobAttemptMiddleware = (function(
    \Illuminate\Queue\Jobs\Job,
    string,
    \Hacklar\ManagedJobHandler,
): Awaitable<void>);
type TypedJobHandler<T> = (function(
    \Illuminate\Queue\Jobs\Job,
    T,
): Awaitable<void>);
type TypedJobFailed<T> = (function(
    \Illuminate\Queue\Jobs\Job,
    T,
    \Throwable,
): Awaitable<void>);
type TypedJobMiddleware<T> = (function(
    \Illuminate\Queue\Jobs\Job,
    T,
    \Hacklar\TypedJobHandler<T>,
): Awaitable<void>);

type JobAttemptResult = shape(
    'status' => \Hacklar\JobAttemptStatus,
    ?'delay' => int,
    ?'failure' => \Throwable,
);
