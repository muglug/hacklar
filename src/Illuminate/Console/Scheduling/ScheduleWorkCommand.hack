namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Str};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Contracts\Process\InvokedProcess;
use type Illuminate\Support\ProcessUtils;
use type Hacklar\OptionType;

/**
 * Laravel's schedule:work command: starts an Artisan schedule:run
 * subprocess at the top of every minute and relays its output. SIGINT and
 * SIGTERM stop new runs and let running ones finish; HHVM does not deliver
 * SIGQUIT to Hack handlers, so it is not trapped. HHVM dispatches signals
 * only when asked, so each 100ms tick calls pcntl_signal_dispatch. A
 * frozen Hacklar\Clock advances instead of sleeping.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's worker loop is extended to drive it in tests. */
class ScheduleWorkCommand extends \Illuminate\Console\Command {
    protected vec<InvokedProcess> $executions = vec[];

    protected bool $shouldQuit = false;

    public function __construct(
        protected ?\Illuminate\Process\Factory $process = null,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'schedule:work [--run-output-file=FILE] [--whisper]',
            0,
            0,
            dict[
                'run-output-file' => OptionType::VALUE,
                'whisper' => OptionType::FLAG,
            ],
            async $input ==> {
                await $this->handle($input);
            },
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel command handle returns the exit status. */
    public async function handle(CommandInput $input): Awaitable<int> {
        $this->setInput($input);
        await $this->info('   INFO  Running scheduled tasks.');
        $command = Artisan::formatCommandString('schedule:run');
        if ($input->flag('whisper')) $command .= ' --whisper';
        $file = $input->option('run-output-file');
        if ($file is nonnull && $file !== '')
            $command .= ' >> '.ProcessUtils::escapeArgument($file).' 2>&1';
        $this->listenForSignals();
        try {
            return await $this->work($command);
        } finally {
            \pcntl_signal(\SIGINT, \SIG_DFL);
            \pcntl_signal(\SIGTERM, \SIG_DFL);
        }
    }

    protected async function work(string $command): Awaitable<int> {
        $lastExecutionStartedAt = $this->minute() - 600;
        while (true) {
            await $this->sleep();
            // Once a stop signal has been received we stop scheduling new
            // runs so that the worker can let in-flight executions finish.
            $now = $this->seconds();
            $minute = $now - $now % 60;
            if (
                !$this->shouldQuit &&
                $now % 60 === 0 &&
                $minute !== $lastExecutionStartedAt
            ) {
                $factory = $this->process ?? new \Illuminate\Process\Factory();
                $this->executions[] =
                    $factory->newPendingProcess()->forever()->start($command);
                $lastExecutionStartedAt = $minute;
            }
            $running = vec[];
            foreach ($this->executions as $execution) {
                $output =
                    $execution->latestOutput().$execution->latestErrorOutput();
                $trimmed = Str\trim_left($output, "\n");
                if ($trimmed !== '') await $this->getOutput()->write($trimmed);
                if ($execution->running()) $running[] = $execution;
            }
            $this->executions = $running;
            if ($this->shouldQuit && C\is_empty($this->executions)) return 0;
        }
    }

    protected function listenForSignals(): void {
        $stop = (int $_) ==> {
            $this->shouldQuit = true;
        };
        \pcntl_signal(\SIGINT, $stop);
        \pcntl_signal(\SIGTERM, $stop);
    }

    protected async function sleep(): Awaitable<void> {
        $clock = $this->clock;
        if ($clock is nonnull && $clock->isFrozen()) {
            $clock->advanceMicroseconds(100000);
        } else {
            await \HH\Asio\usleep(100 * 1000);
        }
        \pcntl_signal_dispatch();
    }

    private function seconds(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    private function minute(): int {
        $now = $this->seconds();
        return $now - $now % 60;
    }
}
