namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Dict, Math, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Contracts\Cache\Repository as Cache;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\Client\Factory as Http;
use type Illuminate\Support\Str as Strings;

// A page of the documentation index: its title and its sections' titles,
// by slug.
type DocsPage = shape(
    'title' => string,
    'sections' => dict<string, shape('title' => string, ...)>,
    ...
);

/**
 * Laravel's docs. Hack differences:
 * - Laravel's custom strategies are PHP files named by the
 *   ARTISAN_DOCS_ASK_STRATEGY and ARTISAN_DOCS_OPEN_STRATEGY environment
 *   variables and loaded with require; HHVM cannot load PHP files, so
 *   neither is supported. setUrlOpener() still replaces the opener.
 * - The page question goes through the command's OutputStyle
 *   (askWithCompletion()) in place of Laravel Prompts' suggest().
 * - The HTTP client is the Http facade's factory and the cache is the
 *   container's cache repository (an array store without one), where
 *   Laravel injects both into handle().
 * - A search (artisan docs -- terms) is detected from the process
 *   arguments, as Laravel reads $_SERVER['argv']; the command accepts any
 *   number of arguments and checks the page and section count itself, as
 *   Laravel ignores validation errors when searching.
 * - The built-in openers run through the Process factory, and an
 *   executable is found with `command -v`.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's command is extensible. */
class DocsCommand extends \Illuminate\Console\Command {
    protected string $description = 'Access the Laravel documentation';

    protected string $help =
        'If you would like to perform a content search against the documentation, you may call: <fg=green>php artisan docs -- </><fg=green;options=bold;>search query here</>';

    // The HTTP client instance.
    protected ?Http $http = null;

    // The cache repository implementation.
    protected ?Cache $cache = null;

    // The custom URL opener.
    protected ?(function(string): Awaitable<void>) $urlOpener = null;

    // The custom documentation version to open.
    protected ?string $version = null;

    // The operating system family: PHP_OS here, as HHVM has no
    // PHP_OS_FAMILY and runs only on Linux and macOS (Darwin).
    protected string $systemOsFamily = \PHP_OS;

    // Hack-only: the process arguments, where Laravel reads
    // $_SERVER['argv'].
    protected ?vec<string> $argv = null;

    public function __construct(protected Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'docs [PAGE] [SECTION]',
            0,
            \PHP_INT_MAX,
            dict[],
            $input ==> $this->handle($input),
        );
        $artisan->describe('docs', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (!$this->isSearching() && C\count($this->arguments()) > 2) {
            throw new \Hacklar\CommandUsageError('Too many arguments.');
        }

        $container = $this->laravel->container();
        $this->http ??= \Illuminate\Support\Facades\Http::getFacadeRoot();
        $this->cache ??= $container->bound<Cache>()
            ? $container->get<Cache>()
            : new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\ArrayStore(),
            );

        await $this->openUrl();

        await $this->refreshDocs();
    }

    // Open the documentation URL.
    protected async function openUrl(): Awaitable<void> {
        $url = await $this->url();

        await $this->components
            ->info('Opening the docs to: <fg=yellow>'.$url.'</>');

        await $this->open($url);
    }

    // The URL to the documentation page.
    protected async function url(): Awaitable<string> {
        if ($this->isSearching()) {
            return 'https://laravel.com/docs/'.
                $this->version().
                '?'.
                \Illuminate\Support\Arr::query(
                    dict['q' => $this->searchQuery()],
                );
        }

        $page = await $this->page();

        return Str\trim(
            'https://laravel.com/docs/'.
            $this->version().
            '/'.
            $page.
            '#'.
            ((await $this->section($page)) ?? ''),
            '#/',
        );
    }

    // The page to open.
    protected async function page(): Awaitable<string> {
        $page = await $this->resolvePage();

        if ($page is null) {
            await $this->components
                ->warn('Unable to determine the page you are trying to visit.');

            return '/';
        }

        return $page;
    }

    // Determine the page to open.
    protected async function resolvePage(): Awaitable<?string> {
        if (!$this->getOutput()->interactive && $this->didNotRequestPage()) {
            return '/';
        }

        if ($this->didNotRequestPage()) {
            return await $this->askForPage();
        }

        return await $this->guessPage($this->argument(0) ?? '');
    }

    // Determine if the user requested a specific page when calling the
    // command.
    protected function didNotRequestPage(): bool {
        return $this->argument(0) is null;
    }

    // Ask the user which page they would like to open.
    protected async function askForPage(): Awaitable<?string> {
        return await $this->askForPageViaAutocomplete();
    }

    // Ask the user which page they would like to open using autocomplete.
    protected async function askForPageViaAutocomplete(): Awaitable<?string> {
        $pages = await $this->pages();
        $choice = await $this->outputComponents()->askWithCompletion(
            'Which page would you like to open?',
            Vec\map($pages, $page ==> $page['title']),
            '',
        );

        $matched = C\first_key(Dict\filter(
            $pages,
            $page ==> $page['title'] === $choice ||
                Str\lowercase($page['title']) === $choice,
        ));

        if (($matched ?? '') !== '') {
            return $matched;
        }

        return await $this->guessPage($choice);
    }

    // Guess the page the user is attempting to open.
    protected async function guessPage(string $search): Awaitable<?string> {
        return self::guess(
            Dict\map(await $this->pages(), $page ==> $page['title']),
            $search,
        );
    }

    // The section the user specifically asked to open.
    protected async function section(string $page): Awaitable<?string> {
        if ($this->didNotRequestSection()) {
            return null;
        }

        return await $this->guessSection($page);
    }

    // Determine if the user requested a specific section when calling the
    // command.
    protected function didNotRequestSection(): bool {
        return $this->argument(1) is null;
    }

    // Guess the section the user is attempting to open.
    protected async function guessSection(string $page): Awaitable<?string> {
        return self::guess(
            Dict\map(
                await $this->sectionsFor($page),
                $section ==> $section['title'],
            ),
            $this->argument(1) ?? '',
        );
    }

    // Hack-only: Laravel's matching of a search against titles, shared by
    // guessPage() and guessSection(): the first title that starts with the
    // search, else the best similar_text() score of at least
    // min(3, length), preferring titles that contain the search.
    private static function guess(
        dict<string, string> $titles,
        string $search,
    ): ?string {
        $needle = Strings::slug($search, ' ');
        foreach ($titles as $slug => $title) {
            if (Str\starts_with(Strings::slug($title, ' '), $needle)) {
                return $slug;
            }
        }

        $minimum = Math\minva(3, Str\length($search));
        $scored = vec[];
        $index = 0;
        foreach ($titles as $slug => $title) {
            $percent = 0.0;
            $score = \similar_text(
                Strings::slug($title, ' '),
                $needle,
                /* HAKANA_IGNORE[UnusedInoutAssignment] similar_text() requires it. */
                inout $percent,
            );
            if ($score >= $minimum) {
                $scored[] = tuple(
                    $slug,
                    $score,
                    Str\contains(Strings::slug($title, ' '), $needle) ? 1 : 0,
                    $index,
                );
            }
            $index++;
        }

        $sorted = Vec\sort($scored, ($a, $b) ==> {
            if ($a[2] !== $b[2]) return $b[2] <=> $a[2];
            if ($a[1] !== $b[1]) return $b[1] <=> $a[1];
            return $a[3] <=> $b[3];
        });

        return C\first($sorted)[0] ?? null;
    }

    // Open the URL in the user's browser.
    protected async function open(string $url): Awaitable<void> {
        $opener = $this->urlOpener;
        if ($opener is nonnull) {
            await $opener($url);
        } else if (C\contains(vec['Darwin', 'Linux'], $this->systemOsFamily)) {
            await $this->openViaBuiltInStrategy($url);
        } else {
            await $this->components->warn(
                'Unable to open the URL on your system. You will need to open it yourself or create a custom opener for your system.',
            );
        }
    }

    // Open the URL via the built in strategy.
    protected async function openViaBuiltInStrategy(
        string $url,
    ): Awaitable<void> {
        $process = new \Illuminate\Process\Factory();
        $candidates = $this->systemOsFamily === 'Darwin'
            ? vec['open']
            : vec['xdg-open', 'wslview'];

        $binary = null;
        foreach ($candidates as $candidate) {
            $found =
                await $process->run('command -v '.\escapeshellarg($candidate));
            if ($found->successful()) {
                $binary = $candidate;
                break;
            }
        }

        if ($binary is null) {
            await $this->components->warn(
                'Unable to open the URL on your system. You will need to open it yourself or create a custom opener for your system.',
            );

            return;
        }

        (await $process->run(\escapeshellcmd($binary.' '.$url)))->throw();
    }

    // The available sections for the page.
    public async function sectionsFor(
        string $page,
    ): Awaitable<dict<string, shape('title' => string, ...)>> {
        return (await $this->pages())[$page]['sections'] ?? dict[];
    }

    // The pages available to open.
    public async function pages(): Awaitable<dict<string, DocsPage>> {
        $pages = dict[];
        $raw = (await $this->docs())['pages'] ?? dict[];
        if (!($raw is KeyedContainer<_, _>)) return $pages;
        foreach ($raw as $slug => $page) {
            if (!($page is KeyedContainer<_, _>)) continue;
            $sections = dict[];
            $rawSections = $page['sections'] ?? dict[];
            if ($rawSections is KeyedContainer<_, _>) {
                foreach ($rawSections as $key => $section) {
                    if (!($section is KeyedContainer<_, _>)) continue;
                    $sections[(string)$key] =
                        shape('title' => (string)($section['title'] ?? ''));
                }
            }
            $pages[(string)$slug] = shape(
                'title' => (string)($page['title'] ?? ''),
                'sections' => $sections,
            );
        }
        return $pages;
    }

    // Get the documentation index as a collection.
    public async function docs(): Awaitable<KeyedContainer<arraykey, mixed>> {
        $docs = await ($this->cache as nonnull)->remember(
            'artisan.docs.{'.$this->version().'}.index',
            self::twoMonths(),
            async () ==> ((await $this->fetchDocs())->throw()->json()),
        );
        return $docs is KeyedContainer<_, _> ? $docs : dict[];
    }

    // Refresh the cached copy of the documentation index.
    protected async function refreshDocs(): Awaitable<void> {
        $response = await $this->fetchDocs();

        if ($response->successful()) {
            await ($this->cache as nonnull)->put(
                'artisan.docs.{'.$this->version().'}.index',
                $response->json(),
                self::twoMonths(),
            );
        }
    }

    // Fetch the documentation index from the Laravel website.
    protected function fetchDocs(
    ): Awaitable<\Illuminate\Http\Client\Response> {
        return ($this->http as nonnull)
            ->get('https://laravel.com/docs/'.$this->version().'/index.json');
    }

    // Hack-only: Laravel's CarbonInterval::months(2), in seconds.
    private static function twoMonths(): int {
        return 60 * 60 * 24 * 61;
    }

    // Determine the version of the docs to open.
    protected function version(): string {
        return
            Strings::before($this->version ?? $this->laravel->version(), '.').
            '.x';
    }

    // The search query the user provided.
    protected function searchQuery(): string {
        return Str\join(Vec\drop($this->processArguments(), 3), ' ');
    }

    // Determine if the command is intended to perform a search.
    protected function isSearching(): bool {
        return ($this->processArguments()[2] ?? null) === '--';
    }

    // Hack-only: the process arguments, as $_SERVER['argv'] holds them.
    protected function processArguments(): vec<string> {
        $argv = $this->argv;
        if ($argv is nonnull) return $argv;
        $global = \HH\global_get('argv');
        return $global is Traversable<_>
            ? Vec\map($global, $argument ==> (string)$argument)
            : vec[];
    }

    // Set the documentation version.
    public function setVersion(string $version): this {
        $this->version = $version;

        return $this;
    }

    // Set a custom URL opener.
    public function setUrlOpener(
        ?(function(string): Awaitable<void>) $opener,
    ): this {
        $this->urlOpener = $opener;

        return $this;
    }

    // Set the system operating system family.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setSystemOsFamily(string $family): this {
        $this->systemOsFamily = $family;

        return $this;
    }

    // Hack-only: set the process arguments, as a test sets
    // $_SERVER['argv'].
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent like the other setters. */
    public function setProcessArguments(?vec<string> $argv): this {
        $this->argv = $argv;

        return $this;
    }
}
