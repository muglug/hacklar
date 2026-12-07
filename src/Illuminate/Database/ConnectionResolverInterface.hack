namespace Illuminate\Database;

interface ConnectionResolverInterface {
    // The named connection, or the default one when $name is null.
    public function connection(?string $name = null): \Hacklar\Executor;
    public function getDefaultConnection(): string;
    public function setDefaultConnection(string $name): void;
}
