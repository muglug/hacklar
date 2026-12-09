namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Console\{CommandInput, OutputStyle};
use type Illuminate\Console\View\Components\Factory;

/**
 * Laravel's command input and output helpers. Arguments are positional,
 * so argument() takes an index. Setting the output also builds the
 * components factory. input() returns the CommandInput; Laravel's
 * input($key, $default) form, which returns mixed, is the CommandInput's
 * own typed accessors here (string(), integer(), all() and so on).
 * Verbosity levels are -1 (quiet) to 3 (debug), where Symfony uses its
 * bit flags.
 */
trait InteractsWithIO {
    private ?CommandInput $input = null;
    private ?OutputStyle $output = null;
    // Set with the output, as Laravel's Command::run() does.
    <<__LateInit>> protected Factory $components;

    // The default verbosity of output commands.
    protected int $verbosity = 0;

    // The mapping between human readable verbosity levels and the output's.
    protected dict<string, int> $verbosityMap = dict[
        'v' => 1,
        'vv' => 2,
        'vvv' => 3,
        'quiet' => -1,
        'normal' => 0,
    ];

    // Retrieve the command's input as a CommandInput instance.
    public function input(): CommandInput {
        $input = $this->input;
        invariant($input is nonnull, 'The command has no input yet');
        return $input;
    }

    public function setInput(CommandInput $input): void {
        $this->input = $input;
        $this->setOutput($input->io);
    }

    public function setOutput(OutputStyle $output): void {
        $this->output = $output;
        $this->components = new Factory($output);
    }

    // The console components factory, which Laravel's commands reach as
    // $this->components.
    public function outputComponents(): Factory {
        return $this->components;
    }

    // Set the verbosity level: a name from the verbosity map or a level.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function setVerbosity(arraykey $level): void {
        $this->verbosity = $this->parseVerbosity($level);
    }

    // Get the verbosity level in terms of the output's levels.
    protected function parseVerbosity(?arraykey $level = null): int {
        $level ??= '';
        if ($level is int) return $level;
        return $this->verbosityMap[$level] ?? $this->verbosity;
    }

    public function getOutput(): OutputStyle {
        $output = $this->output;
        invariant($output is nonnull, 'The command has no output yet');
        return $output;
    }

    public function hasArgument(int $name): bool {
        return C\contains_key($this->arguments(), $name);
    }

    public function argument(int $key): ?string {
        return $this->arguments()[$key] ?? null;
    }

    public function arguments(): vec<string> {
        return $this->input?->arguments ?? vec[];
    }

    public function hasOption(string $name): bool {
        return C\contains_key($this->options(), $name);
    }

    public function option(string $key): ?string {
        return $this->options()[$key] ?? null;
    }

    public function options(): dict<string, string> {
        return $this->input?->options() ?? dict[];
    }

    // A style of 'error' or 'warning' writes to the error stream; the
    // others are plain lines, since output carries no colour tags.
    public async function line(
        string $string,
        ?string $style = null,
        ?int $verbosity = null,
    ): Awaitable<void> {
        $verbosity = $this->parseVerbosity($verbosity);
        $output = $this->getOutput();
        if ($output->verbosity < $verbosity) return;
        if ($style === 'error' || $style === 'warning') {
            await $output->error($string);
        } else {
            await $output->line($string, $verbosity);
        }
    }

    public function info(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        return $this->line($string, 'info', $verbosity);
    }

    public function comment(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        return $this->line($string, 'comment', $verbosity);
    }

    public function question(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        return $this->line($string, 'question', $verbosity);
    }

    public function warn(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        return $this->line($string, 'warning', $verbosity);
    }

    public function error(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        return $this->line($string, 'error', $verbosity);
    }

    public async function alert(
        string $string,
        ?int $verbosity = null,
    ): Awaitable<void> {
        $border = Str\repeat('*', Str\length($string) + 12);
        await $this->comment($border, $verbosity);
        await $this->comment('*     '.$string.'     *', $verbosity);
        await $this->comment($border, $verbosity);
        await $this->newLine();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public async function newLine(int $count = 1): Awaitable<this> {
        for ($i = 0; $i < $count; $i++)
            await $this->line('');
        return $this;
    }

    public function ask(
        string $question,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->getOutput()->ask($question, $default);
    }

    // Prompt the user for input with auto completion.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function anticipate(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->askWithCompletion($question, $choices, $default);
    }

    // Prompt the user for input with auto completion. Laravel also takes
    // a callable that supplies the choices.
    public function askWithCompletion(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->outputComponents()
            ->askWithCompletion($question, $choices, $default);
    }

    public function secret(string $question): Awaitable<string> {
        return $this->getOutput()->secret($question);
    }

    public function confirm(
        string $question,
        bool $default = false,
    ): Awaitable<bool> {
        return $this->getOutput()->confirm($question, $default);
    }

    public function choice(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->getOutput()->choice($question, $choices, $default);
    }

    // A plain text table with columns padded to their widest cell.
    public async function table(
        vec<string> $headers,
        vec<vec<string>> $rows,
    ): Awaitable<void> {
        foreach (
            \HackCompat\Console\Components::tableLines($headers, $rows) as $line
        )
            await $this->line($line);
    }

    // Laravel's withProgressBar() over an iterable: the callback gets each
    // value, the bar and the key, and the steps are returned. Laravel's
    // integer form has no Hack counterpart, as there is no int|iterable
    // union; progress() gives a bar for a number of steps.
    public async function withProgressBar<
        Tk as arraykey,
        Tv,
        T as KeyedContainer<Tk, Tv>,
    >(
        T $totalSteps,
        (function(Tv, \Hacklar\ConsoleProgress, Tk): Awaitable<void>) $callback,
    ): Awaitable<T> {
        $bar = await $this->getOutput()
            ->progress(\HH\Lib\C\count($totalSteps), '');
        try {
            foreach ($totalSteps as $key => $value) {
                await $callback($value, $bar, $key);
                await $bar->advance(1);
            }
        } catch (\Throwable $error) {
            await $bar->finish(' failed');
            throw $error;
        }
        await $bar->finish(' complete');
        return $totalSteps;
    }
}
