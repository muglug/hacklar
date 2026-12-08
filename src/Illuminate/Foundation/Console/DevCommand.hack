namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Foundation\{
    Application,
    DevCommandArray,
    DevCommandMode,
    DevCommands,
};
use type Illuminate\Support\NodePackageManager;
use type Hacklar\OptionType;

/**
 * Laravel's dev: runs the registered dev processes through
 * @laravel/multiplex. Hack differences:
 * - HHVM has no Windows build, so Laravel's Windows path (concurrently,
 *   run through the Process facade) is not taken; buildConcurrentlyCommand()
 *   is kept.
 * - The multiplexer replaces the process with pcntl_exec() when it can,
 *   as in Laravel, and runs through passthru() otherwise.
 * - The title's application name is APP_NAME (Laravel's app.name), with
 *   the base path's directory name when it is Laravel's default.
 * - Options are long only (--stream, not -s).
 * - The failure status is raised as a Hacklar\CommandFailed without a
 *   message, as handlers return no status.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's command is extensible. */
class DevCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\Prohibitable;

    protected string $description = 'Run the dev processes';

    protected NodePackageManager $packageManager;

    public function __construct(
        protected Application $laravel,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?NodePackageManager $packageManager = null,
    ) {
        $this->packageManager = $packageManager ?? new NodePackageManager();
    }

    // The options the command takes.
    public static function optionSpec(): dict<string, OptionType> {
        return dict[
            'stream' => OptionType::FLAG,
            'tabs' => OptionType::FLAG,
            'inline' => OptionType::FLAG,
            'timestamps' => OptionType::FLAG,
            'no-restart' => OptionType::FLAG,
            'json' => OptionType::FLAG,
            'buffer-size' => OptionType::VALUE,
            'stream-buffer-size' => OptionType::VALUE,
        ];
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'dev [--stream] [--tabs] [--inline] [--timestamps] [--no-restart] [--json] [--buffer-size=BUFFER-SIZE] [--stream-buffer-size=STREAM-BUFFER-SIZE]',
            0,
            0,
            self::optionSpec(),
            $input ==> $this->handle($input),
        );
        $artisan->describe('dev', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        if (await $this->isProhibited()) {
            throw new \Hacklar\CommandFailed('', 1);
        }

        $exitCode = $this->runViaMultiplex(DevCommands::commands());
        if ($exitCode !== 0) {
            throw new \Hacklar\CommandFailed('', $exitCode);
        }
    }

    // Run the dev commands via @laravel/multiplex.
    protected function runViaMultiplex(vec<DevCommandArray> $devCommands): int {
        $multiplexCommand = $this->buildMultiplexCommand($devCommands);

        $command = $this->packageManager->getExecCommand($multiplexCommand);

        if (\function_exists('pcntl_exec')) {
            \pcntl_exec('/usr/bin/env', vec['sh', '-c', $command]);
        }

        $exitCode = 0;
        \passthru($command, inout $exitCode);

        return $exitCode;
    }

    // Build the multiplex command.
    protected function buildMultiplexCommand(
        vec<DevCommandArray> $devCommands,
    ): string {
        $args = Vec\map(
            $devCommands,
            $devCommand ==> Str\join(
                vec[
                    $devCommand['name'].'@'.($devCommand['color'] ?? ''),
                    $devCommand['command'],
                ],
                ',',
            ),
        );

        if ($this->option('tabs') is nonnull) {
            $mode = DevCommandMode::TABS;
        } else if ($this->option('stream') is nonnull) {
            $mode = DevCommandMode::STREAM;
        } else if ($this->option('inline') is nonnull) {
            $mode = DevCommandMode::INLINE;
        } else {
            $mode = DevCommands::mode();
        }

        $flags = Vec\map(
            Vec\keys(Dict\filter(dict[
                'stream' => $mode === DevCommandMode::STREAM,
                'inline' => $mode === DevCommandMode::INLINE,
                'timestamps' => $this->option('timestamps') is nonnull ||
                    DevCommands::shouldIncludeTimestamps(),
                'no-restart' => $this->option('no-restart') is nonnull ||
                    !DevCommands::shouldAutoRestart(),
                'json' => $this->option('json') is nonnull,
            ])),
            $flag ==> '--'.$flag,
        );

        $bufferSize = $this->option('buffer-size') ??
            ((string)DevCommands::getBufferSize());
        if ($bufferSize !== '' && $bufferSize !== '0') {
            $flags[] = '--buffer-size='.\escapeshellarg($bufferSize);
        }

        $streamBufferSize = $this->option('stream-buffer-size') ??
            ((string)DevCommands::getStreamBufferSize());
        if ($streamBufferSize !== '' && $streamBufferSize !== '0') {
            $flags[] =
                '--stream-buffer-size='.\escapeshellarg($streamBufferSize);
        }

        $name = \Illuminate\Support\Env::get('APP_NAME', 'Laravel');
        $title = 'artisan dev · '.
            (
                $name === 'Laravel'
                    ? \basename($this->laravel->basePath())
                    : $name
            );

        $command = '@laravel/multiplex --title '.\escapeshellarg($title);

        if (!C\is_empty($flags)) {
            $command .= ' '.Str\join($flags, ' ');
        }

        $command .=
            ' '.Str\join(Vec\map($args, $arg ==> \escapeshellarg($arg)), ' ');

        return $command;
    }

    // Build the concurrently command, which Laravel runs on Windows.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function buildConcurrentlyCommand(
        vec<DevCommandArray> $devCommands,
    ): string {
        $names = Vec\map($devCommands, $command ==> $command['name']);
        $commands = Vec\map($devCommands, $command ==> $command['command']);
        $colors = Vec\map($devCommands, $command ==> $command['color'] ?? '');

        $command = Str\format(
            'concurrently -c "%s" "%s" --names=%s',
            Str\join($colors, ','),
            Str\join($commands, '" "'),
            Str\join($names, ','),
        );

        if (
            DevCommands::shouldAutoRestart() &&
            $this->option('no-restart') is null
        ) {
            $command .= ' --restart-tries=5 --restart-after=1000';
        } else {
            $command .= ' --kill-others-on-fail';
        }

        if (
            $this->option('timestamps') is nonnull ||
            DevCommands::shouldIncludeTimestamps()
        ) {
            $command .= ' --timestamp-format="HH:mm:ss" -p "{time} [{name}]"';
        }

        return $command;
    }
}
