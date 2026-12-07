namespace Laravel\Workflow;
type DriverStart = shape(
    'id' => string,
    'name' => string,
    'route' => string,
    'payload' => string,
    'context' => ?string,
    'at' => int,
    'key' => ?string,
    'unique' => ?string,
    'attributes' => dict<string, string>,
    'purge' => bool,
    'tokens' => vec<string>,
);

type DriverRun = shape(
    'id' => string,
    'name' => string,
    'route' => string,
    'payload' => ?string,
    'context' => ?string,
    'state' => string,
    'generation' => int,
    'physical' => string,
    'at' => ?int,
    'updated_at' => int,
    'output' => ?string,
    'error' => ?string,
    'errors' => int,
    'attributes' => dict<string, string>,
    ?'waits' => vec<\Laravel\Workflow\WorkflowWait>,
);

enum DriverClaimStatus: string {
    CLAIMED = 'claimed';
    BUSY = 'busy';
    STALE = 'stale';
}

type DriverClaim = shape(
    'status' => \Laravel\Workflow\DriverClaimStatus,
    'run' => ?\Laravel\Workflow\DriverRun,
    'lease' => ?string,
);

type DriverDelivery = shape(
    'id' => string,
    'name' => string,
    'route' => string,
    'generation' => int,
    'physical' => string,
    'at' => int,
);

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications can register their own workflow driver. */
interface WorkflowDriver {
    public function timestamp(): int;

    // Reserve the unique start key and requested tokens with the initial delivery.
    public function start(
        \Laravel\Workflow\DriverStart $start,
    ): Awaitable<string>;
    public function find(string $id): Awaitable<?\Laravel\Workflow\DriverRun>;

    // Claim requires the exact current physical delivery and generation.
    public function claim(
        string $id,
        string $physical,
        int $generation,
        int $ttl,
    ): Awaitable<\Laravel\Workflow\DriverClaim>;
    public function renew(string $id, string $lease, int $ttl): Awaitable<bool>;
    public function release(string $id, string $lease): Awaitable<void>;
    public function guard(string $id, string $lease): Awaitable<void>;

    // Close the lease and persist the terminal result or next delivery together.
    // A suspension must check for messages that arrived before the wait was saved.
    // A stale lease returns null. A terminal result retains context for observers.
    public function finish(
        string $id,
        string $lease,
        string $state,
        ?string $output,
        ?string $error,
        ?int $at,
        vec<\Laravel\Workflow\WorkflowWait> $waits,
    ): Awaitable<?\Laravel\Workflow\DriverRun>;
    public function cancel(
        string $id,
        ?string $reason,
    ): Awaitable<?\Laravel\Workflow\DriverRun>;
    public function retry(string $id, string $route): Awaitable<bool>;

    // Handler access checks the lease, including when replaying a saved result.
    public function journal(
        string $id,
        string $lease,
        string $key,
    ): Awaitable<?string>;
    public function record(
        string $id,
        string $lease,
        string $key,
        string $value,
    ): Awaitable<string>;
    public function attribute(
        string $id,
        string $lease,
        string $key,
        string $value,
    ): Awaitable<void>;
    public function claimToken(
        string $id,
        string $lease,
        string $token,
    ): Awaitable<void>;
    // Signals are at position 0. Inbox and token positions begin at 1. A deadline
    // limits receipt time, including when the handler replays after that deadline.
    public function read(
        string $id,
        string $lease,
        string $kind,
        string $name,
        int $position,
        ?int $deadline = null,
    ): Awaitable<?string>;
    // Append once per request key, and ready a matching wait in the same mutation.
    public function deliver(
        string $kind,
        string $name,
        string $value,
        ?string $id = null,
        ?string $requestKey = null,
        ?string $expectedOwner = null,
        ?string $lease = null,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume>;
    public function waiting(string $token): Awaitable<?string>;
    public function owner(string $token): Awaitable<?string>;

    // Relay acknowledges the same physical delivery it staged. Recovery rotates it.
    public function pending(
        string $route,
        int $limit,
    ): Awaitable<vec<\Laravel\Workflow\DriverDelivery>>;
    public function published(string $id, string $physical): Awaitable<void>;
    // Return overdue, published runs ordered by ID, strictly beyond the cursor.
    public function recoverable(
        string $route,
        int $now,
        int $grace,
        int $limit,
        ?string $after = null,
    ): Awaitable<vec<\Laravel\Workflow\DriverRun>>;
    public function recover(string $id, string $physical): Awaitable<bool>;
    public function recent(
        int $limit,
        dict<string, string> $matching,
        ?string $state,
        ?string $name,
    ): Awaitable<vec<\Laravel\Workflow\DriverRun>>;
    public function prune(int $before): Awaitable<int>;
}
