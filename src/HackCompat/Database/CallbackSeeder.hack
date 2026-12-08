namespace HackCompat\Database;

// A seeder over a seeding function, for seeders registered as functions
// (packages register seeders that way).
final class CallbackSeeder extends \Illuminate\Database\Seeder {
    public function __construct(
        private (function(\Hacklar\Transaction): Awaitable<void>) $callback,
    ) {}

    <<__Override>>
    public function run(\Hacklar\Transaction $tx): Awaitable<void> {
        return ($this->callback)($tx);
    }
}
