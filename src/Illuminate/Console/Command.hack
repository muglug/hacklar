namespace Illuminate\Console;

use namespace HH\Lib\{C, Math, Str, Vec};

/**
 * Laravel's console command base. Commands here register a typed handler
 * with the console application; this base holds the input and output of
 * the current run and offers Laravel's helpers over them. Arguments are
 * positional, so argument() takes an index.
 */
abstract class Command {
    private ?CommandInput $input = null;
    private ?OutputStyle $output = null;
    private bool $hidden = false;
    private ?Application $application = null;

    // The console application the command is registered on, which call()
    // runs other commands through.
    public function setApplication(?Application $application = null): void {
        $this->application = $application;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getApplication(): ?Application {
        return $this->application;
    }

    // Laravel's CallsCommands: runs another command of the application with
    // this command's output and returns its exit code. Arguments are the
    // command's tokens, such as '--force'.
    public function call(
        string $command,
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        return $this->runCommand($command, $arguments, $this->getOutput());
    }

    // Runs another command with its output discarded.
    public function callSilent(
        string $command,
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        return $this->runCommand(
            $command,
            $arguments,
            OutputStyle::scripted(
                new \HH\Lib\IO\MemoryHandle(),
                new \HH\Lib\IO\MemoryHandle(),
                new \HH\Lib\IO\MemoryHandle(),
                false,
            ),
        );
    }

    protected function runCommand(
        string $command,
        vec<string> $arguments,
        OutputStyle $output,
    ): Awaitable<int> {
        $application = $this->application;
        invariant(
            $application is nonnull,
            'The command is not registered on an application',
        );
        return
            $application->run(Vec\concat(vec[$command], $arguments), $output);
    }

    public function setInput(CommandInput $input): void {
        $this->input = $input;
        $this->output = $input->io;
    }

    public function setOutput(OutputStyle $output): void {
        $this->output = $output;
    }

    public function getOutput(): OutputStyle {
        $output = $this->output;
        invariant($output is nonnull, 'The command has no output yet');
        return $output;
    }

    public function isHidden(): bool {
        return $this->hidden;
    }

    public function setHidden(bool $hidden = true): this {
        $this->hidden = $hidden;
        return $this;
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
        $verbosity ??= 0;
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

    public async function newLine(int $count = 1): Awaitable<void> {
        for ($i = 0; $i < $count; $i++)
            await $this->line('');
    }

    public function ask(
        string $question,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->getOutput()->ask($question, $default);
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
        $all = Vec\concat(vec[$headers], $rows);
        $columns = Math\max(Vec\map($all, $row ==> C\count($row))) ?? 0;
        $widths = Vec\map(
            Vec\range(0, $columns - 1),
            $column ==> Math\max(
                Vec\map($all, $row ==> Str\length($row[$column] ?? '')),
            ) ??
                0,
        );
        $rule = '+'.
            Str\join(
                Vec\map($widths, $width ==> Str\repeat('-', $width + 2)),
                '+',
            ).
            '+';
        $render = (vec<string> $row) ==> '| '.
            Str\join(
                Vec\map_with_key(
                    $widths,
                    ($column, $width) ==>
                        Str\pad_right($row[$column] ?? '', $width),
                ),
                ' | ',
            ).
            ' |';
        await $this->line($rule);
        await $this->line($render($headers));
        await $this->line($rule);
        foreach ($rows as $row)
            await $this->line($render($row));
        await $this->line($rule);
    }

    public function withProgressBar<T>(
        vec<T> $totalSteps,
        (function(T): Awaitable<void>) $callback,
    ): Awaitable<void> {
        return $this->getOutput()->progressEach(
            $totalSteps,
            '',
            ($item, $_progress) ==> $callback($item),
        );
    }

    // Stops the command with a failure; the console prints the message.
    public function fail(?string $exception = null): noreturn {
        throw new \Hacklar\CommandFailed(
            $exception ?? 'Command failed manually.',
            1,
        );
    }
}
