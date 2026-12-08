namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Foundation\AboutFormat;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Str as Strings;
use type Hacklar\OptionType;

// A value add() records: a label and its value, or a dict of them.
case type AboutData = string | dict<string, string>;

// A detail's value, given whether the output is JSON.
type AboutValue = (function(bool): mixed);

/**
 * Laravel's about. Configuration is typed per service, so the details come
 * from the application and the environment: the drivers are the
 * BROADCAST_CONNECTION, CACHE_STORE, DB_CONNECTION, LOG_CHANNEL,
 * MAIL_MAILER, QUEUE_CONNECTION and SESSION_DRIVER variables, with
 * Laravel's skeleton defaults, and the version line reports HHVM where
 * Laravel reports PHP and Composer. Octane, Scout and the failover and
 * stack details are left out. Views count as cached when
 * storage/framework/views holds files.
 *
 * add() takes a label and value or a dict of them; Laravel's callable and
 * class-name data are addUsing(), since Hack cannot tell a callable apart
 * from other values.
 */
final class AboutCommand extends \Illuminate\Console\Command {
    // The data to display.
    private static dict<string, vec<(string, AboutValue)>> $data = dict[];

    // The registered callables that add custom data to the command output.
    private static vec<(function(): void)> $customDataResolvers = vec[];

    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'about [--only=SECTION] [--json]',
            0,
            0,
            dict['only' => OptionType::VALUE, 'json' => OptionType::FLAG],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->gatherApplicationInformation();

        $order = dict['Environment' => 0, 'Cache' => 1, 'Drivers' => 2];
        $sections = $this->sections();
        $data = vec[];
        foreach (self::$data as $section => $items) {
            if (
                C\is_empty($sections) ||
                C\contains($sections, $this->toSearchKeyword($section))
            )
                $data[] = tuple($section, $items);
        }
        $positions = dict[];
        foreach ($data as $index => list($section, $_))
            $positions[$section] = ($order[$section] ?? 99) * 10000 + $index;
        $data = Vec\sort_by($data, $pair ==> $positions[$pair[0]]);

        if ($this->option('json') is nonnull) {
            await $this->displayJson($data);
        } else {
            await $this->displayDetail($data);
        }

        await $this->newLine();
    }

    // Display the application information as a detail view.
    protected async function displayDetail(
        vec<(string, vec<(string, AboutValue)>)> $data,
    ): Awaitable<void> {
        foreach ($data as list($section, $items)) {
            await $this->newLine();

            await $this->components
                ->twoColumnDetail('  <fg=green;options=bold>'.$section.'</>');

            if ($section !== 'Environment')
                $items = Vec\sort_by($items, $item ==> $item[0]);
            foreach ($items as list($label, $value)) {
                await $this->components
                    ->twoColumnDetail($label, self::display($value(false)));
            }
        }
    }

    // Display the application information as JSON.
    protected function displayJson(
        vec<(string, vec<(string, AboutValue)>)> $data,
    ): Awaitable<void> {
        $output = dict[];
        foreach ($data as list($section, $items)) {
            $details = dict[];
            foreach ($items as list($label, $value))
                $details[$this->toSearchKeyword($label)] = $value(true);
            $output[Strings::snake($section)] = $details;
        }

        return $this->getOutput()
            ->line(\strip_tags((string)\json_encode($output)));
    }

    // Gather information about the application.
    protected async function gatherApplicationInformation(): Awaitable<void> {
        self::$data = dict[];

        $formatEnabledStatus = (mixed $value) ==>
            $value === true ? '<fg=yellow;options=bold>ENABLED</>' : 'OFF';
        $formatCachedStatus = (mixed $value) ==> $value === true
            ? '<fg=green;options=bold>CACHED</>'
            : '<fg=yellow;options=bold>NOT CACHED</>';

        $maintenance = await $this->laravel->isDownForMaintenance();
        self::addValues('Environment', dict[
            'Application Name' => self::env('APP_NAME', 'Laravel'),
            'Laravel Version' => $this->laravel->version(),
            'HHVM Version' => \HHVM_VERSION,
            'Environment' => $this->laravel->environment(),
            'Debug Mode' => self::format(
                $this->laravel->hasDebugModeEnabled(),
                $formatEnabledStatus,
            ),
            'URL' => Str\replace_every(
                self::env('APP_URL', 'http://localhost'),
                dict['http://' => '', 'https://' => ''],
            ),
            'Maintenance Mode' =>
                self::format($maintenance, $formatEnabledStatus),
            'Timezone' => \date_default_timezone_get(),
            'Locale' => $this->laravel->getLocale(),
        ]);

        self::addValues('Cache', dict[
            'Config' => self::format(
                $this->laravel->configurationIsCached(),
                $formatCachedStatus,
            ),
            'Events' => self::format(
                $this->laravel->eventsAreCached(),
                $formatCachedStatus,
            ),
            'Routes' => self::format(
                $this->laravel->routesAreCached(),
                $formatCachedStatus,
            ),
            'Views' => self::format(
                $this->hasCompiledFiles(
                    $this->laravel->storagePath('framework/views'),
                ),
                $formatCachedStatus,
            ),
        ]);

        self::addValues('Drivers', dict[
            'Broadcasting' => self::env('BROADCAST_CONNECTION', 'log'),
            'Cache' => self::env('CACHE_STORE', 'database'),
            'Database' => self::env('DB_CONNECTION', 'sqlite'),
            'Logs' => self::env('LOG_CHANNEL', 'stack'),
            'Mail' => self::env('MAIL_MAILER', 'log'),
            'Queue' => self::env('QUEUE_CONNECTION', 'database'),
            'Session' => self::env('SESSION_DRIVER', 'database'),
        ]);

        foreach (self::$customDataResolvers as $resolver)
            $resolver();
    }

    // Determine whether the given directory holds files.
    protected function hasCompiledFiles(string $path): bool {
        $files = \glob($path.'/*');
        return $files is vec<_> && !C\is_empty($files);
    }

    // Add additional data to the output of the "about" command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function add(
        string $section,
        AboutData $data,
        ?string $value = null,
    ): void {
        self::$customDataResolvers[] = () ==>
            self::addToSection($section, $data, $value);
    }

    // Hack-only: add() for data a callable returns when the command runs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function addUsing(
        string $section,
        (function(): dict<string, mixed>) $data,
    ): void {
        self::$customDataResolvers[] = () ==>
            self::addValues($section, $data());
    }

    // Add additional data to the output of the "about" command.
    protected static function addToSection(
        string $section,
        AboutData $data,
        ?string $value = null,
    ): void {
        if ($data is dict<_, _>) {
            self::addValues($section, $data);
        } else {
            self::addValues($section, dict[$data => $value]);
        }
    }

    // Hack-only: record labelled values; a value may be a formatter from
    // format().
    private static function addValues(
        string $section,
        KeyedContainer<string, mixed> $values,
    ): void {
        $items = self::$data[$section] ?? vec[];
        foreach ($values as $label => $value) {
            $items[] = tuple($label, self::formatter($value));
        }
        self::$data[$section] = $items;
    }

    // Hack-only: a value as a formatter. Closures from format() are kept.
    private static function formatter(mixed $value): AboutValue {
        if ($value is AboutFormat) return $value->resolve;
        return (bool $_json) ==> $value;
    }

    // Get the sections provided to the command.
    protected function sections(): vec<string> {
        return Vec\map(
            Vec\filter(
                Str\split($this->option('only') ?? '', ','),
                $only ==> $only !== '',
            ),
            $only ==> $this->toSearchKeyword($only),
        );
    }

    // Materialize a function that formats a given value for CLI or JSON
    // output.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function format(
        mixed $value,
        ?(function(mixed): mixed) $console = null,
        ?(function(mixed): mixed) $json = null,
    ): AboutFormat {
        return new AboutFormat((bool $isJson) ==> {
            if ($isJson && $json is nonnull) {
                return $json($value);
            } else if (!$isJson && $console is nonnull) {
                return $console($value);
            }

            return $value;
        });
    }

    // Format the given string for searching.
    protected function toSearchKeyword(string $value): string {
        return Strings::snake(Str\lowercase($value));
    }

    // Flush the registered about data.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function flushState(): void {
        self::$data = dict[];
        self::$customDataResolvers = vec[];
    }

    // Hack-only: a value as display text.
    private static function display(mixed $value): string {
        if ($value is string) return $value;
        if ($value is bool) return $value ? 'true' : 'false';
        if ($value is null) return '';
        if ($value is num) return (string)$value;
        return (string)\json_encode($value);
    }

    // Hack-only: an environment variable, or the default when unset.
    private static function env(string $name, string $default): string {
        $value = \getenv($name);
        return $value is string && $value !== '' ? $value : $default;
    }
}
