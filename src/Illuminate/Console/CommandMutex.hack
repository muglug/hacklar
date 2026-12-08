namespace Illuminate\Console;

// Laravel's isolation mutex for commands that must not overlap.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications supply their own implementations. */
interface CommandMutex {
    // Attempt to obtain a command mutex for the given command.
    public function create(Command $command): Awaitable<bool>;

    // Determine if a command mutex exists for the given command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function exists(Command $command): Awaitable<bool>;

    // Release the mutex for the given command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forget(Command $command): Awaitable<bool>;
}
