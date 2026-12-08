namespace Illuminate\Contracts\Redis;

/**
 * Laravel's Illuminate\Contracts\Redis\Connector, which builds connections
 * from a connection's config. Laravel's phpredis and Predis connectors are
 * not ported: Illuminate\Redis\Connections\Connection speaks RESP itself,
 * and RedisManager::extend() registers a connection creator by name.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel contract for application connectors. */
interface Connector {
    // Create a connection to a Redis server.
    public function connect(
        dict<string, mixed> $config,
        dict<string, mixed> $options,
    ): \Illuminate\Redis\Connections\Connection;

    // Create a connection to a Redis cluster.
    public function connectToCluster(
        dict<string, mixed> $config,
        dict<string, mixed> $clusterOptions,
        dict<string, mixed> $options,
    ): \Illuminate\Redis\Connections\Connection;
}
