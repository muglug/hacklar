namespace Illuminate\Queue\Jobs;

/**
 * A job run at once on the sync connection. A release cannot postpone it,
 * so release() only marks it, as in Laravel.
 */
final class SyncJob extends Job {}
