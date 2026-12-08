namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Container\Container;
use type Illuminate\Support\NodePackageManager;

/**
 * Laravel's registry of the processes `artisan dev` runs. Artisan
 * commands run through this project's Artisan command line
 * (Console\Application::formatCommandString), where Laravel writes
 * "php artisan". Laravel adds the Pail log tail by default when its
 * provider is loaded; Pail is not ported. The registering frame and its
 * priority come from debug_backtrace() as in Laravel; a frame without a
 * file is skipped rather than resolved through reflection.
 */
abstract final class DevCommands {
    private static ?NodePackageManager $packageManager = null;
    private static int $colorCount = 0;
    private static dict<string, DevCommand> $commands = dict[];
    private static vec<string> $onlyCommands = vec[];
    private static vec<string> $exceptCommands = vec[];
    private static vec<string> $order = vec[];
    private static DevCommandMode $mode = DevCommandMode::TABS;
    private static bool $withTimestamps = false;
    private static bool $autoRestart = true;
    private static bool $withoutVendorCommands = false;
    private static bool $withoutDefaultCommands = false;
    private static ?int $bufferSize = null;
    private static ?int $streamBufferSize = null;

    private static function app(): ?Application {
        $container = Container::getInstance();
        return $container->bound<Application>()
            ? $container->get<Application>()
            : null;
    }

    // Register the default dev commands.
    public static function registerDefaults(): void {
        $app = self::app();
        if ($app is null || !$app->runningInConsole()) return;

        self::artisan('serve', 'server');
        self::artisan('queue:listen --tries=1 --timeout=0', 'queue');

        if (\is_file($app->basePath('package.json'))) self::node('dev', 'vite');
    }

    // Register a dev command.
    public static function register(
        string $command,
        ?string $name = null,
    ): DevCommand {
        $app = self::app();
        if ($app is null || !$app->runningInConsole())
            return new DevCommand('', dict[], '');

        $trace = \debug_backtrace(\DEBUG_BACKTRACE_IGNORE_ARGS);
        $frames = vec[];
        foreach ($trace as $frame)
            /* HAKANA_IGNORE[RedundantTypeComparison] hh types backtrace frames as mixed. */
            if ($frame is KeyedContainer<_, _>) {
                $entry = dict[];
                foreach ($frame as $key => $value)
                    /* HAKANA_IGNORE[RedundantTypeComparison] hh types backtrace keys as mixed. */
                    if ($key is string) $entry[$key] = $value;
                $frames[] = $entry;
            }
        $source = self::resolveSource($frames);
        $priority = self::resolvePriority($frames, $app);

        $devCommand = new DevCommand($command, $source, $name, $priority);

        $existing = self::$commands[$devCommand->name()] ?? null;

        if (
            $existing is null ||
            $devCommand->priority() >= $existing->priority()
        )
            self::$commands[$devCommand->name()] = $devCommand;

        return $devCommand;
    }

    // Register an Artisan dev command.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static function artisan(
        string $command,
        ?string $name = null,
    ): DevCommand {
        return self::register(
            \Illuminate\Console\Application::formatCommandString($command),
            $name ?? DevCommand::nameFromCommand($command),
        );
    }

    // Register a Node package manager script as a dev command.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static function node(
        string $command,
        ?string $name = null,
    ): DevCommand {
        return self::register(
            self::getPackageManager()->getRunCommand($command),
            $name ?? DevCommand::nameFromCommand($command),
        );
    }

    // Register a Node package binary as a dev command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function nodeExec(
        string $command,
        ?string $name = null,
    ): DevCommand {
        return self::register(
            self::getPackageManager()->getExecCommand($command),
            $name ?? DevCommand::nameFromCommand($command),
        );
    }

    // Get the registered dev commands.
    public static function commands(): vec<DevCommandArray> {
        $commands = vec[];

        foreach (self::$commands as $command) {
            if (
                self::$withoutVendorCommands &&
                $command->priority() === DevCommand::PRIORITY_VENDOR
            ) continue;

            if (
                self::$withoutDefaultCommands &&
                $command->priority() === DevCommand::PRIORITY_DEFAULT
            ) continue;

            $cmd = $command->toArray();
            $name = (string)$cmd['name'];

            $only = self::$onlyCommands;
            $excluded = self::listed(self::$exceptCommands, $name);
            if (
                (!C\is_empty($only) && !self::listed($only, $name)) || $excluded
            )
                continue;

            $commands[] = $cmd;
        }

        $commands = self::applyOrder($commands);

        return self::fillInEmptyColors($commands);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function inline(): void {
        self::$mode = DevCommandMode::INLINE;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function stream(): void {
        self::$mode = DevCommandMode::STREAM;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function tabs(): void {
        self::$mode = DevCommandMode::TABS;
    }

    public static function mode(): DevCommandMode {
        return self::$mode;
    }

    public static function withTimestamps(): void {
        self::$withTimestamps = true;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function shouldIncludeTimestamps(): bool {
        return self::$withTimestamps;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function disableAutoRestart(): void {
        self::$autoRestart = false;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function shouldAutoRestart(): bool {
        return self::$autoRestart;
    }

    public static function bufferSize(int $lines): void {
        self::$bufferSize = $lines;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getBufferSize(): ?int {
        return self::$bufferSize;
    }

    public static function streamBufferSize(int $lines): void {
        self::$streamBufferSize = $lines;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getStreamBufferSize(): ?int {
        return self::$streamBufferSize;
    }

    // Order the commands by the configured order; others keep their place
    // after the ordered ones.
    protected static function applyOrder(
        vec<DevCommandArray> $commands,
    ): vec<DevCommandArray> {
        if (self::$order === vec[]) return $commands;

        $positions = Dict\flip(self::$order);

        return Vec\sort_by(
            $commands,
            $command ==> $positions[$command['name']] ?? \PHP_INT_MAX,
        );
    }

    protected static function fillInEmptyColors(
        vec<DevCommandArray> $commands,
    ): vec<DevCommandArray> {
        foreach ($commands as $i => $command) {
            $color = $command['color'];
            if ($color is null || $color === '') {
                $commands[$i]['color'] = self::getColor($commands);
            }
        }

        return $commands;
    }

    protected static function getColor(vec<DevCommandArray> $commands): string {
        $colors =
            Vec\map(DevCommandColor::getValues(), $color ==> (string)$color);
        $existing = keyset[];
        foreach ($commands as $command) {
            $color = $command['color'];
            if ($color is nonnull && $color !== '') $existing[] = $color;
        }
        $available =
            Vec\filter($colors, $color ==> !C\contains_key($existing, $color));

        $color = $available[0] ?? null;
        if ($color is nonnull) return $color;
        $color = $colors[self::$colorCount % C\count($colors)];
        self::$colorCount++;
        return $color;
    }

    protected static function resolveSource(
        vec<DevCommandSource> $trace,
    ): DevCommandSource {
        foreach ($trace as $frame) {
            if (($frame['file'] ?? null) === __FILE__) continue;

            if (($frame['class'] ?? null) === nameof self) continue;

            return $frame;
        }

        return dict[];
    }

    protected static function resolvePriority(
        vec<DevCommandSource> $trace,
        Application $app,
    ): int {
        foreach ($trace as $frame) {
            $file = $frame['file'] ?? null;
            $class = $frame['class'] ?? null;

            if ($file === __FILE__) continue;

            if (
                $class === nameof self &&
                ($frame['function'] ?? null) === 'registerDefaults'
            )
                return DevCommand::PRIORITY_DEFAULT;

            if (!($file is string) || $file === '') continue;
            if (
                $file ===
                    $app->basePath(
                        \Illuminate\Console\Application::$artisanBinary,
                    )
            )
                continue;

            if (!Str\contains($file, $app->basePath('vendor')))
                return DevCommand::PRIORITY_USERLAND;
        }

        return DevCommand::PRIORITY_VENDOR;
    }

    private static function listed(vec<string> $names, string $name): bool {
        return C\contains($names, $name);
    }

    public static function only(string ...$names): void {
        self::$onlyCommands = vec($names);
    }

    public static function except(string ...$names): void {
        self::$exceptCommands = vec($names);
    }

    public static function order(vec<string> $names): void {
        self::$order = $names;
    }

    public static function withoutVendorCommands(): void {
        self::$withoutVendorCommands = true;
    }

    public static function withoutDefaultCommands(): void {
        self::$withoutDefaultCommands = true;
    }

    protected static function getPackageManager(): NodePackageManager {
        $manager = self::$packageManager ?? new NodePackageManager();
        self::$packageManager = $manager;
        return $manager;
    }

    // Reset the registry, as Laravel's tests do through reflection.
    public static function flushState(): void {
        self::$packageManager = null;
        self::$colorCount = 0;
        self::$commands = dict[];
        self::$onlyCommands = vec[];
        self::$exceptCommands = vec[];
        self::$order = vec[];
        self::$mode = DevCommandMode::TABS;
        self::$withTimestamps = false;
        self::$autoRestart = true;
        self::$withoutVendorCommands = false;
        self::$withoutDefaultCommands = false;
        self::$bufferSize = null;
        self::$streamBufferSize = null;
    }
}
