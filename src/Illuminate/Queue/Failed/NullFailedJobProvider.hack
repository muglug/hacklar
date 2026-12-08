namespace Illuminate\Queue\Failed;

use type Hacklar\FailedJob;

/**
 * Laravel's failed-job store that keeps nothing (the "null" failed
 * driver). log returns null where Laravel's returns nothing.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class NullFailedJobProvider
    implements CountableFailedJobProvider, FailedJobProviderInterface {
    // Log a failed job into storage: it is discarded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function log(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $connection,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $queue,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $payload,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Throwable $exception,
    ): Awaitable<?string> {
        return async {
            return null;
        };
    }

    // Get the IDs of all of the failed jobs.
    public async function ids(?string $queue = null): Awaitable<vec<string>> {
        return vec[];
    }

    // Get a list of all of the failed jobs.
    public async function all(): Awaitable<vec<FailedJob>> {
        return vec[];
    }

    // Get a single failed job.
    public async function find(string $id): Awaitable<?FailedJob> {
        return null;
    }

    // Delete a single failed job from storage.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function forget(string $id): Awaitable<bool> {
        return true;
    }

    // Flush all of the failed jobs from storage.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function flush(
        ?int $hours = null,
        ?string $queue = null,
    ): Awaitable<int> {
        return 0;
    }

    // Count the failed jobs.
    public async function count(
        ?string $connection = null,
        ?string $queue = null,
    ): Awaitable<int> {
        return 0;
    }
}
