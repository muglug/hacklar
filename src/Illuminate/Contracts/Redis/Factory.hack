namespace Illuminate\Contracts\Redis;

// Laravel's Illuminate\Contracts\Redis\Factory.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract for application managers. */
interface Factory {
    // Get a Redis connection by name.
    public function connection(
        ?string $name = null,
    ): \Illuminate\Redis\Connections\Connection;
}
