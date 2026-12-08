namespace Illuminate\Console;

// Laravel's isolation mutex for commands that must not overlap.
interface CommandMutex {
    // Attempt to obtain a command mutex for the given command.
    public function create(Command $command): Awaitable<bool>;

    // Determine if a command mutex exists for the given command.
    public function exists(Command $command): Awaitable<bool>;

    // Release the mutex for the given command.
    public function forget(Command $command): Awaitable<bool>;
}
