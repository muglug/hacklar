namespace Illuminate\Contracts\Console;

// Laravel's console Application contract, implemented by
// Illuminate\Console\Application. Commands take string parameters and run
// asynchronously, returning their exit code.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface Application {
    // Run an Artisan console command by name.
    public function call(
        string $command,
        vec<string> $parameters = vec[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Console\OutputStyle $outputBuffer = null,
    ): Awaitable<int>;

    // Get the output from the last command.
    public function output(): string;
}
