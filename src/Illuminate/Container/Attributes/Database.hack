namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Database\DatabaseManager;

// The named database connection, from the container's database manager.
/* HAKANA_IGNORE[MissingFinalOrAbstract] DB extends it. */
class Database
    implements \Illuminate\Contracts\Container\ContextualAttribute<
        \Hacklar\ReadWriteConnection,
    > {
    public function __construct(public ?string $connection = null) {}

    public function resolve(
        Container $container,
    ): \Hacklar\ReadWriteConnection {
        return
            $container->make<DatabaseManager>()->connection($this->connection);
    }
}
