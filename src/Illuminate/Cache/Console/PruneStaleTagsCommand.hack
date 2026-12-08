namespace Illuminate\Cache\Console;

use type Illuminate\Cache\{CacheManager, RedisStore};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;

// Laravel's cache:prune-stale-tags command (Redis only). Laravel's
// method_exists check on the store is a type test for RedisStore.
final class PruneStaleTagsCommand extends \Illuminate\Console\Command {
    public function __construct(protected CacheManager $cache) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'cache:prune-stale-tags [store]',
            0,
            1,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $store = $this->cache->store($this->argument(0))->getStore();
        if ($store is RedisStore) await $store->flushStaleTags();
        await $this->info('Stale cache tags pruned successfully.');
    }
}
