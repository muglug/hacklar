namespace Illuminate\Database\Connectors;

// Laravel's ConnectorInterface: opens the driver handle (Laravel's PDO)
// for a connection configuration.
interface ConnectorInterface {
    public function connect(
        \Illuminate\Database\ConnectionConfig $config,
    ): Awaitable<\Hacklar\Driver>;
}
