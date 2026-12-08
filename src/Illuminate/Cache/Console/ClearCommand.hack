namespace Illuminate\Cache\Console;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Filesystem\Filesystem;
use type Hacklar\OptionType;

/**
 * Laravel's cache:clear command. A failure stops the command with its
 * message and exit status 1, which the console prints. $cachePath is the
 * application's storage/framework/cache directory, where stale real-time
 * facade files are deleted. Laravel's string events cache:clearing and
 * cache:cleared are not ported. A prohibited command (Prohibitable) warns
 * and exits with status 1.
 */
final class ClearCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\Prohibitable;

    public function __construct(
        protected CacheManager $cache,
        protected Filesystem $files,
        protected string $cachePath,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'cache:clear [store] [--tags=TAGS] [--locks]',
            0,
            1,
            dict['tags' => OptionType::VALUE, 'locks' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        if ($input->flag('locks')) {
            await $this->clearLocks();
            return;
        }
        $successful = await $this->cache()->flush();
        $this->flushFacades();
        if (!$successful)
            $this->fail(
                'Failed to clear cache. Make sure you have the appropriate permissions.',
            );
        await $this->info('Application cache cleared successfully.');
    }

    protected async function clearLocks(): Awaitable<void> {
        if (!C\is_empty($this->tags()))
            $this->fail('Cache tags cannot be used when clearing locks.');
        try {
            $successful = await $this->cache()->flushLocks();
        } catch (\BadMethodCallException $_) {
            $this->fail('This cache store does not support clearing locks.');
        }
        if (!$successful)
            $this->fail(
                'Failed to clear cache locks. Make sure you have the appropriate permissions.',
            );
        await $this->info('Application cache locks cleared successfully.');
    }

    // Deletes the compiled real-time facade files.
    public function flushFacades(): void {
        if (!$this->files->exists($this->cachePath)) return;
        foreach ($this->files->files($this->cachePath) as $file) {
            $path = $file->getPathname();
            if (Regex\matches($path, re'/facade-.*\.php$/'))
                $this->files->delete($path);
        }
    }

    protected function cache(): Repository {
        $cache = $this->cache->store($this->argument(0));
        $tags = $this->tags();
        return C\is_empty($tags) ? $cache : $cache->tags($tags);
    }

    protected function tags(): vec<string> {
        return Vec\filter(
            Str\split($this->option('tags') ?? '', ','),
            $tag ==> $tag !== '',
        );
    }
}
