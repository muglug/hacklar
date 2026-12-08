namespace Illuminate\Cache\Console;

use type Illuminate\Cache\CacheManager;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;

// Laravel's cache:forget command: removes one key from a store.
final class ForgetCommand extends \Illuminate\Console\Command {
    // Create a new cache forget command instance.
    public function __construct(protected CacheManager $cache) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'cache:forget key [store]',
            1,
            2,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $key = $this->argument(0) as nonnull;
        await $this->cache->store($this->argument(1))->forget($key);
        await $this->info(
            'The ['.$key.'] key has been removed from the cache.',
        );
    }
}
