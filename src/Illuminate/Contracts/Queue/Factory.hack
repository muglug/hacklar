namespace Illuminate\Contracts\Queue;

/**
 * Laravel's queue factory. Connections open over a database connection,
 * which keeps the transactional outbox, and resolve to null for the
 * built-in database, sync and discard connections, which Hacklar\JobQueue
 * runs itself.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Factory {
    // Resolve a queue connection instance.
    public function connection(
        \Illuminate\Database\Connection $db,
        ?string $name = null,
    ): ?\Illuminate\Queue\Queue;
}
