namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Regex, Str};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\View\Components\Component;
use type Illuminate\Contracts\Process\InvokedProcess;
use type Illuminate\Foundation\Application;
use type Illuminate\Process\Factory as Process;
use type Illuminate\Support\ProcessUtils;

/**
 * Laravel's serve. Laravel starts PHP's built-in server with its
 * server.php router; here it starts HHVM's proxygen server with the
 * application's public/index.php as the global document, as `make serve`
 * does. A process running from a bytecode repo passes the repo along
 * (Illuminate\Console\Application::phpBinary()).
 *
 * As in Laravel, the server restarts when the environment file changes
 * (unless --no-reload), with only $passthroughVariables kept from the
 * loaded environment, and a server that fails on its default port is
 * retried on the next one, up to --tries times.
 *
 * Hack differences:
 * - --host and --port default to SERVER_HOST and SERVER_PORT, then
 *   127.0.0.1 and 8000, when the command reads them: signature defaults
 *   are not applied here (Laravel's configureDefaults()).
 * - The running message is shown when the server starts, where Laravel
 *   waits for PHP's "Development Server" log line. The server's output
 *   is passed through a line at a time to standard output; Laravel's
 *   request log formatting (getDateFromLine() and the request pool)
 *   parses PHP's server log, which proxygen does not write.
 *   getRequestPortFromLine() is kept for that log format.
 * - PHP_CLI_SERVER_WORKERS (Laravel's initialize()) has no proxygen
 *   counterpart and is left out.
 * - On a trapped signal the server is signalled and the command exits,
 *   where Laravel waits up to ten seconds for it to stop.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's command is extensible. */
class ServeCommand extends \Illuminate\Console\Command {
    use \Illuminate\Support\InteractsWithTime;

    // The name and signature of the console command.
    protected ?string $signature = 'serve
                    {--host= : The host address to serve the application on}
                    {--port= : The port to serve the application on}
                    {--tries=10 : The max number of ports to attempt to serve from}
                    {--no-reload : Do not reload the development server on .env file changes}';

    // The console command description.
    protected string $description =
        'Serve the application on the HHVM development server';

    // The current port offset.
    protected int $portOffset = 0;

    // The server output not yet written: the start of its last line.
    protected string $outputBuffer = '';

    // Indicates if the "Server running on..." output message has been
    // displayed.
    protected bool $serverRunningHasBeenDisplayed = false;

    // The environment variables that should be passed from host machine to
    // the server process.
    public static vec<string> $passthroughVariables = vec[
        'APP_ENV',
        'HERD_PHP_81_INI_SCAN_DIR',
        'HERD_PHP_82_INI_SCAN_DIR',
        'HERD_PHP_83_INI_SCAN_DIR',
        'HERD_PHP_84_INI_SCAN_DIR',
        'HERD_PHP_85_INI_SCAN_DIR',
        'IGNITION_LOCAL_SITES_PATH',
        'LARAVEL_SAIL',
        'PATH',
        'PHP_IDE_CONFIG',
        'SYSTEMROOT',
        'XDEBUG_CONFIG',
        'XDEBUG_MODE',
        'XDEBUG_SESSION',
    ];

    /* HAKANA_IGNORE[UnusedOptionalParameter] Tests pass a process factory. */
    public function __construct(
        protected Application $laravel,
        private ?Process $process = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async $_input ==> {
            $status = await $this->handle();
            if ($status !== 0)
                $this->fail(
                    'The server stopped with status '.(string)$status.'.',
                );
        });
    }

    // Execute the console command.
    public async function handle(): Awaitable<int> {
        $environmentFile = $this->laravel->environmentFilePath();

        $hasEnvironment = \file_exists($environmentFile);

        $environmentLastModified = $hasEnvironment
            ? (int)\filemtime($environmentFile)
            : $this->availableAt(30 * 24 * 60 * 60);

        $process = await $this->startProcess($hasEnvironment);

        while ($process->running()) {
            if ($hasEnvironment) {
                \clearstatcache();
            }

            if (
                $this->option('no-reload') is null &&
                $hasEnvironment &&
                (int)\filemtime($environmentFile) > $environmentLastModified
            ) {
                $environmentLastModified = (int)\filemtime($environmentFile);

                await $this->newLine();

                await $this->components
                    ->info('Environment modified. Restarting server...');

                await $process->stop(5.0);

                $this->serverRunningHasBeenDisplayed = false;

                $process = await $this->startProcess($hasEnvironment);
            }

            await \HH\Asio\usleep(500 * 1000);
        }

        $status = (await $process->wait())->exitCode() ?? 1;

        if ($status !== 0 && $this->canTryAnotherPort()) {
            $this->portOffset += 1;

            return await $this->handle();
        }

        return $status;
    }

    // Start a new server process.
    protected async function startProcess(
        bool $hasEnvironment,
    ): Awaitable<InvokedProcess> {
        if (!$this->serverRunningHasBeenDisplayed) {
            $this->serverRunningHasBeenDisplayed = true;
            await $this->components->info(Str\format(
                'Server running on [http://%s:%d].',
                $this->host(),
                $this->port(),
            ));
            $output = $this->getOutput();
            await $output->line(Component::formatFor(
                $output,
                '  <fg=yellow;options=bold>Press Ctrl+C to stop the server</>',
            ));
            await $this->newLine();
        }

        // Variables loaded from the environment file are removed, so the
        // restarted server reads the file again.
        $environment = dict[];
        if ($this->option('no-reload') is null && $hasEnvironment) {
            $loaded = \HH\global_get('_ENV');
            if ($loaded is KeyedContainer<_, _>) {
                foreach ($loaded as $key => $_value) {
                    if (
                        $key is string &&
                        Regex\matches($key, re'/^[A-Za-z_][A-Za-z0-9_]*$/D') &&
                        !$this->shouldPassThroughEnvironmentVariable($key)
                    ) $environment[$key] = null;
                }
            }
        }

        $pending = ($this->process ?? new Process())
            ->newPendingProcess()
            ->forever()
            ->path($this->laravel->basePath());
        if (!C\is_empty($environment)) $pending->env($environment);

        $process = $pending->start(
            $this->serverCommand(),
            $this->handleProcessOutput(),
        );

        $this->trap(
            vec[\SIGTERM, \SIGINT, \SIGHUP, \SIGUSR1, \SIGUSR2],
            ($signal) ==> {
                if ($process->running()) $process->signal($signal);

                exit(0);
            },
        );

        return $process;
    }

    // Get the full server command.
    protected function serverCommand(): string {
        $document = Str\strip_prefix(
            $this->laravel->publicPath('index.php'),
            $this->laravel->basePath(),
        );
        return Str\join(
            vec[
                Artisan::phpBinary(),
                '-m',
                'server',
                ProcessUtils::escapeArgument('-vServer.Type=proxygen'),
                ProcessUtils::escapeArgument('-vServer.IP='.$this->host()),
                ProcessUtils::escapeArgument(
                    '-vServer.Port='.(string)$this->port(),
                ),
                ProcessUtils::escapeArgument('-vAdminServer.Port=0'),
                ProcessUtils::escapeArgument(
                    '-vServer.SourceRoot='.$this->laravel->basePath(),
                ),
                ProcessUtils::escapeArgument(
                    '-vServer.GlobalDocument='.$document,
                ),
            ],
            ' ',
        );
    }

    // Get the host for the command.
    protected function host(): string {
        list($host, $_port) = $this->getHostAndPort();

        return $host;
    }

    // Get the port for the command.
    protected function port(): int {
        $port = $this->portOption();

        if ($port is null) {
            list($_host, $port) = $this->getHostAndPort();
        }

        $port =
            $port is null || $port === '' || $port === '0' ? 8000 : (int)$port;

        return $port + $this->portOffset;
    }

    // Get the host and port from the host option string.
    protected function getHostAndPort(): (string, ?string) {
        $host = $this->option('host');
        if ($host is null) {
            $env = \getenv('SERVER_HOST');
            $host = $env is string ? $env : '127.0.0.1';
        }

        // An IPv6 address is bracketed, as [::1] or [::1]:8000.
        $open = Str\search($host, '[');
        $close = Str\search_last($host, ']');
        if ($open is nonnull && $close is nonnull && $close > $open) {
            $port = Regex\first_match(
                Str\slice($host, $close + 1),
                re'/^:?([0-9]+)/',
            );
            return tuple(
                Str\slice($host, $open, $close - $open + 1),
                $port is null ? null : $port[1],
            );
        }

        $hostParts = Str\split($host, ':');

        return tuple($hostParts[0], $hostParts[1] ?? null);
    }

    // Check if the command has reached its maximum number of port tries.
    protected function canTryAnotherPort(): bool {
        return $this->portOption() is null &&
            (int)($this->option('tries') ?? '10') > $this->portOffset;
    }

    // Determine if the given environment variable should be passed to the
    // server process.
    protected function shouldPassThroughEnvironmentVariable(string $key): bool {
        return C\contains(static::$passthroughVariables, $key);
    }

    // Returns a "callable" to handle the process output.
    protected function handleProcessOutput(): (function(string, string): void) {
        return ($_type, $buffer) ==> {
            $this->outputBuffer .= $buffer;

            $this->flushOutputBuffer();
        };
    }

    // Flush the output buffer: each complete line is written, and the
    // start of the next line is kept.
    protected function flushOutputBuffer(): void {
        $lines = Str\split($this->outputBuffer, "\n");

        $this->outputBuffer = $lines[C\count($lines) - 1];

        for ($i = 0; $i < C\count($lines) - 1; $i++) {
            $line = Str\trim($lines[$i]);
            if ($line === '') continue;
            \file_put_contents('php://stdout', '  '.$line."\n");
        }
    }

    // Get the request port from the given PHP server output.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getRequestPortFromLine(string $line): int {
        $matches = Regex\first_match(
            $line,
            re'/(\[\w+\s\w+\s\d+\s[\d:]+\s\d{4}\]\s)?:(\d+)\s(?:(?:\w+$)|(?:\[.*))/',
        );

        if ($matches is null) {
            throw new \InvalidArgumentException(
                'Failed to extract the request port. Ensure the log line contains a valid port: '.
                $line,
            );
        }

        return (int)$matches[2];
    }

    // Hack-only: the --port option, else SERVER_PORT, as Laravel's
    // configureDefaults() sets the option's default.
    private function portOption(): ?string {
        $port = $this->option('port');
        if ($port is nonnull) return $port;
        $env = \getenv('SERVER_PORT');
        return $env is string && $env !== '' ? $env : null;
    }
}
