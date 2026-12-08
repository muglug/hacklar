namespace Illuminate\Console;

/**
 * Laravel's console command base. Commands here register a typed handler
 * with the console application; this base holds the input and output of
 * the current run and offers Laravel's helpers over them. Arguments are
 * positional, so argument() takes an index.
 */
abstract class Command {
    use Concerns\InteractsWithIO;

    private bool $hidden = false;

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
}
