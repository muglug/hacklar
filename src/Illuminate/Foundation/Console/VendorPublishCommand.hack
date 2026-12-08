namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput, OutputStyle};
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\{CommandUsageError, OptionType};

/**
 * Copies the paths service providers registered with publishes() into the
 * application. Laravel prompts for a provider or tag when none is given;
 * here --provider, --tag or --all is required, and --tag takes one tag or
 * a comma-separated list.
 */
final class VendorPublishCommand extends \Illuminate\Console\Command {
    private static bool $updateMigrationDates = true;
    private ?string $provider = null;
    private vec<string> $tags = vec[];
    private bool $existing = false;
    private bool $force = false;
    private int $publishedAt = 0;

    public function __construct(private Application $app) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'vendor:publish [--existing] [--force] [--all] [--provider=CLASS] [--tag=TAG[,TAG...]]',
            0,
            0,
            dict[
                'existing' => OptionType::FLAG,
                'force' => OptionType::FLAG,
                'all' => OptionType::FLAG,
                'provider' => OptionType::VALUE,
                'tag' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $this->publishedAt = \time();
        $this->existing = $input->flag('existing');
        $this->force = $input->flag('force');
        $this->determineWhatShouldBePublished($input);
        foreach (C\is_empty($this->tags) ? vec[null] : $this->tags as $tag)
            await $this->publishTag($input->io, $tag);
    }

    protected function determineWhatShouldBePublished(
        CommandInput $input,
    ): void {
        $this->provider = null;
        $this->tags = vec[];
        if ($input->flag('all')) return;
        $this->provider = $input->option('provider');
        $tag = $input->option('tag');
        if ($tag is nonnull)
            $this->tags = Vec\filter(
                Vec\map(Str\split($tag, ','), Str\trim<>),
                $name ==> $name !== '',
            );
        if ($this->provider is null && C\is_empty($this->tags))
            throw new CommandUsageError('Specify --provider, --tag or --all');
    }

    protected async function publishTag(
        OutputStyle $io,
        ?string $tag,
    ): Awaitable<void> {
        $paths = $this->pathsToPublish($tag);
        if (C\is_empty($paths)) {
            await $io->line(
                'No publishable resources for tag ['.($tag ?? '').'].',
            );
            return;
        }
        await $io->line(
            'Publishing '.($tag is null ? '' : '['.$tag.'] ').'assets',
        );
        foreach ($paths as $from => $to)
            await $this->publishItem($io, $from, $to);
        await (
            new \Illuminate\Foundation\Events\VendorTagPublished($tag, $paths)
        )
            ->dispatch();
    }

    protected function pathsToPublish(?string $tag): dict<string, string> {
        return ServiceProvider::pathsToPublish($this->provider, $tag);
    }

    protected async function publishItem(
        OutputStyle $io,
        string $from,
        string $to,
    ): Awaitable<void> {
        if (\is_file($from)) {
            await $this->publishFile($io, $from, $to);
        } else if (\is_dir($from)) {
            await $this->publishDirectory($io, $from, $to);
        } else {
            await $io->error("Can't locate path: <".$from.'>');
        }
    }

    private function shouldCopy(string $to): bool {
        $exists = \file_exists($to);
        return $this->existing ? $exists : (!$exists || $this->force);
    }

    protected async function publishFile(
        OutputStyle $io,
        string $from,
        string $to,
    ): Awaitable<void> {
        if (!$this->shouldCopy($to)) {
            await $io->line(
                $this->existing
                    ? 'File ['.$this->relative($to).'] does not exist  SKIPPED'
                    : 'File ['.$this->relative($to).'] already exists  SKIPPED',
            );
            return;
        }
        $to = $this->ensureMigrationNameIsUpToDate($from, $to);
        $this->createParentDirectory(\dirname($to));
        \copy($from, $to);
        await $this->status($io, $from, $to, 'file');
    }

    protected async function publishDirectory(
        OutputStyle $io,
        string $from,
        string $to,
    ): Awaitable<void> {
        $this->moveManagedFiles($from, $to, '');
        await $this->status($io, $from, $to, 'directory');
    }

    // Copies the directory tree under $from to $to, file by file in path
    // order, with the same overwrite rules as single files.
    protected function moveManagedFiles(
        string $from,
        string $to,
        string $prefix,
    ): void {
        $entries = \scandir($from.($prefix === '' ? '' : '/'.$prefix));
        invariant($entries is vec<_>, 'Cannot list the published directory');
        $names = Vec\sort(
            Vec\filter(
                Vec\map($entries, $entry ==> (string)$entry),
                $entry ==> $entry !== '.' && $entry !== '..',
            ),
        );
        foreach ($names as $name) {
            $path = $prefix === '' ? $name : $prefix.'/'.$name;
            $source = $from.'/'.$path;
            if (\is_dir($source)) {
                $this->moveManagedFiles($from, $to, $path);
                continue;
            }
            if (!$this->shouldCopy($to.'/'.$path)) continue;
            $target =
                $to.'/'.$this->ensureMigrationNameIsUpToDate($from, $path);
            $this->createParentDirectory(\dirname($target));
            \copy($source, $target);
        }
    }

    protected function createParentDirectory(string $directory): void {
        if (!\is_dir($directory)) \mkdir($directory, 0755, true);
    }

    // Published migrations get fresh, increasing timestamps in their names.
    protected function ensureMigrationNameIsUpToDate(
        string $from,
        string $to,
    ): string {
        if (!self::$updateMigrationDates) return $to;
        $source = \realpath($from);
        $pattern = re'/\d{4}_(\d{2})_(\d{2})_(\d{6})_/';
        foreach (ServiceProvider::publishableMigrationPaths() as $path) {
            if (
                $source !== false &&
                \realpath($path) === $source &&
                \HH\Lib\Regex\matches($to, $pattern)
            ) {
                $this->publishedAt++;
                return \HH\Lib\Regex\replace(
                    $to,
                    $pattern,
                    \date('Y_m_d_His', $this->publishedAt).'_',
                );
            }
        }
        return $to;
    }

    protected function status(
        OutputStyle $io,
        string $from,
        string $to,
        string $type,
    ): Awaitable<void> {
        return $io->line(
            'Copying '.
            $type.
            ' ['.
            $this->relative($from).
            '] to ['.
            $this->relative($to).
            ']',
        );
    }

    private function relative(string $path): string {
        $real = \realpath($path);
        $resolved = $real is string ? $real : $path;
        return Str\strip_prefix($resolved, $this->app->basePath().'/');
    }

    public static function dontUpdateMigrationDates(): void {
        self::$updateMigrationDates = false;
    }
}
