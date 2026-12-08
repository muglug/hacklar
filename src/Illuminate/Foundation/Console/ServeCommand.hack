namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\Components\Component;
use type Illuminate\Foundation\Application;
use type Illuminate\Process\Factory as Process;
use type Illuminate\Support\ProcessUtils;
use type Hacklar\OptionType;

/**
 * Laravel's serve. Laravel starts PHP's built-in server with its
 * server.php router; here it starts HHVM's proxygen server with the
 * application's public/index.php as the global document, as `make serve`
 * does. A process running from a bytecode repo passes the repo along
 * (Illuminate\Console\Application::phpBinary()). The server's output is
 * passed through as it arrives. Laravel's log parsing, .env reloading,
 * --tries and --no-reload are left out; --host and --port default to
 * SERVER_HOST and SERVER_PORT, then 127.0.0.1 and 8000.
 */
final class ServeCommand extends \Illuminate\Console\Command {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Tests pass a process factory. */
    public function __construct(
        private Application $laravel,
        private ?Process $process = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'serve [--host=HOST] [--port=PORT]',
            0,
            0,
            dict['host' => OptionType::VALUE, 'port' => OptionType::VALUE],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components->info(Str\format(
            'Server running on [http://%s:%s].',
            $this->host(),
            $this->port(),
        ));
        $output = $this->getOutput();
        await $output->line(Component::formatFor(
            $output,
            '  <fg=yellow;options=bold>Press Ctrl+C to stop the server</>',
        ));
        await $this->newLine();

        $result = await ($this->process ?? new Process())
            ->newPendingProcess()
            ->forever()
            ->path($this->laravel->basePath())
            ->run(
                $this->serverCommand(),
                ($type, $buffer) ==> {
                    \file_put_contents(
                        $type === 'err' ? 'php://stderr' : 'php://stdout',
                        $buffer,
                    );
                },
            );
        if (!$result->successful())
            $this->fail(
                'The server stopped with status '.
                (string)($result->exitCode() ?? 1).
                '.',
            );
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
                ProcessUtils::escapeArgument('-vServer.Port='.$this->port()),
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
        $host = $this->option('host');
        if ($host is nonnull) return $host;
        $env = \getenv('SERVER_HOST');
        return $env is string && $env !== '' ? $env : '127.0.0.1';
    }

    // Get the port for the command.
    protected function port(): string {
        $port = $this->option('port');
        if ($port is nonnull) return $port;
        $env = \getenv('SERVER_PORT');
        return $env is string && $env !== '' ? $env : '8000';
    }
}
