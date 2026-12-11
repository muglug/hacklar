namespace HackCompat\Bus;

/**
 * A pipe Illuminate\Bus\Dispatcher::pipeThrough() sends each command run
 * in process through, as Laravel's pipes' handle($command, $next). The
 * method is generic so a pipe keeps the command's result type, which a
 * closure type cannot express.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement their own command pipes. */
interface CommandPipe {
    public function handle<T>(
        (function(): Awaitable<T>) $command,
        (function((function(): Awaitable<T>)): Awaitable<T>) $next,
    ): Awaitable<T>;
}
