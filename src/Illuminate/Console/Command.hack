namespace Illuminate\Console;

/**
 * Laravel's console command base. Commands here register a typed handler
 * with the console application; this base holds the input and output of
 * the current run and offers Laravel's helpers over them. Arguments are
 * positional, so argument() takes an index. A command remembers the
 * console application it registered with (setApplication()), which
 * call() and callSilently() run other commands through.
 */
abstract class Command {
    use Concerns\CallsCommands;
    use Concerns\InteractsWithIO;

    private bool $hidden = false;
    private ?Application $application = null;

    public function isHidden(): bool {
        return $this->hidden;
    }

    public function setHidden(bool $hidden = true): this {
        $this->hidden = $hidden;
        return $this;
    }

    // Stops the command with a failure; the console prints the message.
    public function fail(?string $exception = null): noreturn {
        throw new \Hacklar\CommandFailed(
            $exception ?? 'Command failed manually.',
            1,
        );
    }

    public function setApplication(?Application $application): void {
        $this->application = $application;
    }

    public function getApplication(): ?Application {
        return $this->application;
    }

    // The console application that runs a command called by name.
    <<__Override>>
    protected function resolveCommand(string $command): Application {
        $application = $this->application;
        if ($application is null || !$application->has($command))
            throw new \Hacklar\CommandFailed(
                'The command "'.$command.'" does not exist.',
                1,
            );
        return $application;
    }
}
