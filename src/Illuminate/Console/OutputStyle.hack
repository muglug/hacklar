namespace Illuminate\Console;

use namespace HH\Lib\{C, IO, OS, Str, Vec};

// An answer askQuestion() supplies in place of reading one: text, a
// confirmation, or a multi-select's values.
case type QuestionAnswer = string | bool | vec<string>;

// Laravel's OutputStyle over Symfony's SymfonyStyle. askQuestion() is the
// hook Laravel's testing FakeOutputStyle overrides to answer questions;
// here it returns null to read the answer from the input.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Illuminate\Testing\Console\FakeOutputStyle extends it. */
class OutputStyle implements Contracts\NewLineAware {
    private IO\BufferedReader $input;
    private \Hacklar\SerialQueue $writes;
    private \Illuminate\Support\Defer\DeferredCallbackCollection $deferred;
    private ?\Hacklar\ConsoleProgress $progress = null;
    private ?\Hacklar\TickScope $scope = null;
    private bool $drawn = false;
    private bool $scripted = false;
    // Shared by the copies settings() makes, which write to the same output.
    private \HH\Lib\Ref<int> $newLinesWritten;
    // Laravel's deprecated flag behind newLineWritten(): false until
    // something writes, although newLinesWritten() starts at 1.
    private \HH\Lib\Ref<bool> $newLineWritten;
    public function __construct(
        IO\ReadHandle $input,
        private IO\WriteHandle $output,
        private IO\WriteHandle $errors,
        public bool $interactive,
        public int $verbosity = 0,
        private bool $terminalOutput = false,
        private ?OS\FileDescriptor $terminalInput = null,
    ) {
        $this->input = new IO\BufferedReader($input);
        $this->newLinesWritten = new \HH\Lib\Ref(1);
        $this->newLineWritten = new \HH\Lib\Ref(false);
        $this->writes = new \Hacklar\SerialQueue();
        $this->deferred =
            new \Illuminate\Support\Defer\DeferredCallbackCollection();
    }
    public static function terminal(): \Illuminate\Console\OutputStyle {
        $terminalInput = self::isTerminal(OS\stdin<>) ? OS\stdin() : null;
        return new \Illuminate\Console\OutputStyle(
            IO\request_input(),
            IO\request_output(),
            IO\request_errorx(),
            $terminalInput is nonnull,
            0,
            self::isTerminal(OS\stdout<>) && \getenv('TERM') !== 'dumb',
            $terminalInput,
        );
    }

    public static function scripted(
        IO\MemoryHandle $input,
        IO\MemoryHandle $output,
        IO\MemoryHandle $errors,
        bool $interactive,
    ): \Illuminate\Console\OutputStyle {
        $io = new \Illuminate\Console\OutputStyle(
            $input,
            $output,
            $errors,
            $interactive,
        );
        $io->scripted = true;
        return $io;
    }

    private static function isTerminal(
        (function(): OS\FileDescriptor) $descriptor,
    ): bool {
        try {
            return OS\isatty($descriptor());
        } catch (OS\ErrnoException $error) {
            if ($error->getErrno() !== OS\Errno::EBADF) throw $error;
            return false;
        }
    }
    public function settings(
        bool $unattended,
        int $verbosity,
    ): \Illuminate\Console\OutputStyle {
        $next = clone $this;
        if ($unattended) $next->interactive = false;
        $next->verbosity = $verbosity;
        $next->deferred =
            new \Illuminate\Support\Defer\DeferredCallbackCollection();
        return $next;
    }
    public function deferred(
    ): \Illuminate\Support\Defer\DeferredCallbackCollection {
        return $this->deferred;
    }
    public function withScope(\Hacklar\TickScope $scope): this {
        $next = clone $this;
        $next->scope = $scope;
        return $next;
    }
    public async function out(
        string $bytes,
        int $minimum = 0,
    ): Awaitable<void> {
        if ($this->verbosity >= $minimum)
            await $this->writes->run(async () ==> {
                $active = $this->progress;
                if (!$this->drawn || $active is null) {
                    await $this->output->writeAllAsync($bytes);
                    return;
                }
                $line = Str\ends_with($bytes, "\n") ? $bytes : $bytes."\n";
                await $this->output
                    ->writeAllAsync("\r\x1b[K".$line.$active->frame());
            });
    }
    // Verbosity is -1 for --quiet, 0 by default and 1 to 3 for -v to -vvv.
    public function isQuiet(): bool {
        return $this->verbosity < 0;
    }

    public function isVerbose(): bool {
        return $this->verbosity >= 1;
    }

    public function isVeryVerbose(): bool {
        return $this->verbosity >= 2;
    }

    public function isDebug(): bool {
        return $this->verbosity >= 3;
    }

    public function line(string $message, int $minimum = 0): Awaitable<void> {
        return $this->writeln($message, $minimum);
    }

    public function write(
        string $messages,
        bool $newline = false,
        int $options = 0,
    ): Awaitable<void> {
        $this->newLinesWritten->value =
            $this->trailingNewLineCount($messages) + ($newline ? 1 : 0);
        $this->newLineWritten->value = $this->newLinesWritten->value > 0;
        return $this->out($newline ? $messages."\n" : $messages, $options);
    }

    public function writeln(string $messages, int $type = 0): Awaitable<void> {
        if ($this->verbosity >= $type) {
            $this->newLinesWritten->value =
                $this->trailingNewLineCount($messages) + 1;
            $this->newLineWritten->value = true;
        }
        return $this->out($messages."\n", $type);
    }

    public function newLine(int $count = 1): Awaitable<void> {
        $this->newLinesWritten->value += $count;
        $this->newLineWritten->value = $this->newLinesWritten->value > 0;
        return $this->out(Str\repeat("\n", $count));
    }

    // How many blank-line breaks end what was last written.
    public function newLinesWritten(): int {
        return $this->newLinesWritten->value;
    }

    public function newLineWritten(): bool {
        return $this->newLineWritten->value;
    }

    public function getOutput(): IO\WriteHandle {
        return $this->output;
    }

    // Symfony's isDecorated: whether styles are written as ANSI sequences,
    // which is when the output is a terminal.
    public function isDecorated(): bool {
        return $this->terminalOutput;
    }

    protected function trailingNewLineCount(string $messages): int {
        return
            Str\length($messages) - Str\length(Str\trim_right($messages, "\n"));
    }
    public function error(string $message): Awaitable<void> {
        return $this->writes->run(async () ==> {
            $active = $this->progress;
            if ($this->drawn) await $this->output->writeAllAsync("\r\x1b[K");
            await $this->errors->writeAllAsync($message."\n");
            if ($this->drawn && $active is nonnull)
                await $this->output->writeAllAsync($active->frame());
        });
    }

    private function redrawProgress(): Awaitable<void> {
        return $this->writes->run(async () ==> {
            $active = $this->progress;
            if (
                !$this->terminalOutput ||
                $this->verbosity < 0 ||
                $active is null
            )
                return;
            await $this->output->writeAllAsync("\r\x1b[K".$active->frame());
            $this->drawn = true;
        });
    }

    private function finishProgress(string $message): Awaitable<void> {
        return $this->writes->run(async () ==> {
            $prefix = $this->drawn ? "\r\x1b[K" : '';
            $this->drawn = false;
            $this->progress = null;
            if ($this->verbosity >= 0)
                await $this->output->writeAllAsync($prefix.$message."\n");
        });
    }

    private async function beginProgress(
        ?int $total,
        string $label,
    ): Awaitable<\Hacklar\ConsoleProgress> {
        invariant(
            $this->progress is null,
            'A progress display is already active',
        );
        $progress = new \Hacklar\ConsoleProgress(
            $total,
            $label,
            () ==> $this->redrawProgress(),
            (string $message) ==> $this->finishProgress($message),
        );
        $this->progress = $progress;
        await $this->redrawProgress();
        return $progress;
    }

    public function progress(
        int $total,
        string $label,
    ): Awaitable<\Hacklar\ConsoleProgress> {
        return $this->beginProgress($total, $label);
    }

    private function spinner(
        string $label,
    ): Awaitable<\Hacklar\ConsoleProgress> {
        return $this->beginProgress(null, $label);
    }

    public async function progressEach<T>(
        vec<T> $items,
        string $label,
        (function(T, \Hacklar\ConsoleProgress): Awaitable<void>) $work,
    ): Awaitable<void> {
        $display = await $this->progress(C\count($items), $label);
        try {
            foreach ($items as $item) {
                await $work($item, $display);
                await $display->advance(1);
            }
        } catch (\Throwable $error) {
            await $display->finish($label.' failed');
            throw $error;
        }
        await $display->finish($label.' complete');
    }

    public async function spin<T>(
        string $label,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $display = await $this->spinner($label);
        $timer = new \Laravel\Task\TaskContext();
        $animation = async {
            if (!$this->terminalOutput || $this->verbosity < 0) return;
            try {
                while (true) {
                    await $timer->pause(90);
                    await $display->advance(0);
                }
            } catch (\Laravel\Task\TaskCancelled $_) {
            }
        };
        $invocation = async {
            return await $work();
        };
        $outcome = null;
        try {
            $outcome = await \HH\Asio\wrap($invocation);
        } finally {
            $timer->cancel();
            try {
                await $animation;
            } finally {
                $state =
                    $outcome?->isSucceeded() === true ? ' complete' : ' failed';
                await $display->finish($label.$state);
            }
        }
        return $outcome->getResult();
    }

    public async function readLine(): Awaitable<?string> {
        $line = await $this->input->readLineAsync();
        return $line is null ? null : Str\strip_suffix($line, "\r");
    }
    public async function ask(
        string $question,
        ?string $default = null,
        ?(function(string): ?string) $validate = null,
        bool $multiline = false,
    ): Awaitable<string> {
        $answer = $this->askQuestion($question);
        if ($answer is nonnull) return self::answerText($answer);
        return await $this->prompt(
            $question,
            $default,
            $validate,
            false,
            $multiline,
        );
    }

    // The answer to a question, or null to read it from the input.
    protected function askQuestion(
        string $question,
        vec<string> $_choices = vec[],
    ): ?QuestionAnswer {
        return null;
    }

    private static function answerText(QuestionAnswer $answer): string {
        if ($answer is bool) return $answer ? 'yes' : 'no';
        if ($answer is string) return $answer;
        return Str\join($answer, ',');
    }

    public async function secret(
        string $question,
        ?string $default = null,
        ?(function(string): ?string) $validate = null,
    ): Awaitable<string> {
        $answer = $this->askQuestion($question);
        if ($answer is nonnull) return self::answerText($answer);
        if (!$this->interactive || $this->scripted)
            return await $this->prompt($question, $default, $validate, true);
        $terminal = $this->terminalInput;
        if ($terminal is null || !OS\isatty($terminal))
            throw new \Hacklar\CommandUsageError(
                'A terminal is required to enter a secret',
            );
        return await \Hacklar\TerminalSecret::read(
            $terminal,
            () ==> $this->prompt($question, $default, $validate, true),
        );
    }

    private async function prompt(
        string $question,
        ?string $default,
        ?(function(string): ?string) $validate,
        bool $hidden,
        bool $multiline = false,
    ): Awaitable<string> {
        while (true) {
            $answer = $default;
            if ($this->interactive) {
                if ($hidden) {
                    await $this->output->writeAllAsync($question.' ');
                    $line = await $this->readSecret();
                    await $this->output->writeAllAsync("\n");
                } else {
                    await $this->output->writeAllAsync(
                        $question.
                        ($default is null ? '' : ' ['.$default.']').
                        ($multiline ? ' (press Ctrl+D to continue)' : '').
                        ' ',
                    );
                    $line = await (
                        $multiline ? $this->readMultiline() : $this->readLine()
                    );
                }
                if ($line is null)
                    throw new \Hacklar\CommandUsageError(
                        'Input ended at '.$question,
                    );
                if ($line !== '') $answer = $line;
            }
            $error = $answer is null
                ? 'An answer is required'
                : ($validate is null ? null : $validate($answer));
            if ($error is null && $answer is nonnull) return $answer;
            if (!$this->interactive)
                throw new \Hacklar\CommandUsageError(
                    $question.' '.($error ?? 'Invalid answer'),
                );
            await $this->error($error ?? 'Invalid answer');
        }
    }

    // Symfony's multiline question: lines up to end of input (Ctrl+D) or
    // an empty first line, trimmed as a trimmable question is.
    private async function readMultiline(): Awaitable<?string> {
        $lines = vec[];
        while (true) {
            $line = await $this->readLine();
            if ($line is null) break;
            if ($line === '' && C\is_empty($lines)) return '';
            $lines[] = $line;
        }
        return C\is_empty($lines) ? null : Str\trim(Str\join($lines, "\n"));
    }

    private async function readSecret(): Awaitable<?string> {
        $scope = $this->scope;
        $timeout = $scope is null ? null : 250000000;
        $line = '';
        while ($scope is null || $scope->running()) {
            try {
                $byte = await $this->input->readByteAsync($timeout);
                if ($scope is nonnull && !$scope->running()) break;
                if ($byte === "\n") return Str\strip_suffix($line, "\r");
                $line .= $byte;
            } catch (OS\ErrnoException $error) {
                if ($error->getErrno() === OS\Errno::EPIPE)
                    return $line === '' ? null : Str\strip_suffix($line, "\r");
                if (
                    $error->getErrno() !== OS\Errno::ETIMEDOUT &&
                    $error->getErrno() !== OS\Errno::EAGAIN
                ) throw $error;
            }
        }
        throw new \Hacklar\ConsolePromptCancelled();
    }
    public async function choice(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        invariant(!C\is_empty($choices), 'Empty choice list');
        $answer = $this->askQuestion($question, $choices);
        if ($answer is nonnull) return self::answerText($answer);
        return await $this->prompt(
            $question.' ('.Str\join($choices, '/').')',
            $default,
            $answer ==>
                C\contains($choices, $answer) ? null : 'Select a listed value',
            false,
        );
    }
    public async function select<T as arraykey>(
        string $question,
        vec<\Hacklar\ConsoleItem<T>> $items,
        ?T $default = null,
    ): Awaitable<T> {
        return C\firstx(
            await $this->selectItems(
                $question,
                $items,
                $default is null ? keyset[] : keyset[$default],
                false,
                true,
            ),
        );
    }

    public function multiSelect<T as arraykey>(
        string $question,
        vec<\Hacklar\ConsoleItem<T>> $items,
        keyset<T> $defaults,
        bool $required,
    ): Awaitable<vec<T>> {
        return
            $this->selectItems($question, $items, $defaults, true, $required);
    }

    private async function selectItems<T as arraykey>(
        string $question,
        vec<\Hacklar\ConsoleItem<T>> $items,
        keyset<T> $defaults,
        bool $multiple,
        bool $required,
    ): Awaitable<vec<T>> {
        invariant($items !== vec[], 'Empty choice list');
        $supplied = $this->askQuestion(
            $question,
            Vec\map($items, $item ==> $item['label']),
        );
        if ($supplied is nonnull) {
            $wanted = $supplied is vec<_>
                ? $supplied
                : vec[self::answerText($supplied)];
            return Vec\map(
                Vec\filter(
                    $items,
                    $item ==> C\contains($wanted, (string)$item['value']) ||
                        C\contains($wanted, $item['label']),
                ),
                $item ==> $item['value'],
            );
        }
        $options = dict[];
        $allowed = keyset[];
        $marked = vec[];
        $lines = vec[$question];
        foreach ($items as $position => $item) {
            $number = (string)($position + 1);
            $value = $item['value'];
            invariant(!C\contains($allowed, $value), 'Duplicate menu value');
            $allowed[] = $value;
            $options[$number] = $value;
            if (C\contains($defaults, $value)) $marked[] = $number;
            $hint = $item['hint'] ?? '';
            $lines[] =
                $number.'. '.$item['label'].($hint === '' ? '' : ' - '.$hint);
        }
        invariant(
            C\count($marked) === C\count($defaults),
            'Menu defaults must be listed values',
        );
        $entry = $multiple ? 'Enter comma-separated numbers' : 'Enter a number';
        $lines[] = $required ? $entry : $entry.' (enter - to select none)';
        $fallback = $marked !== vec[]
            ? Str\join($marked, ',')
            : ($required ? null : '-');
        $decode = (string $text): ?vec<T> ==> {
            if ($text === '-') return $required ? null : vec[];
            $parts = Str\split($text, ',');
            if (!$multiple && C\count($parts) !== 1) return null;
            $selected = keyset[];
            foreach ($parts as $part) {
                $number = Str\trim($part);
                if (!C\contains_key($options, $number)) return null;
                $selected[] = $options[$number];
            }
            return
                Vec\filter($options, $value ==> C\contains($selected, $value));
        };
        $answer = await $this->ask(
            Str\join($lines, "\n"),
            $fallback,
            (string $input) ==>
                $decode($input) is nonnull ? null : 'Select a listed number',
        );
        return $decode($answer) as nonnull;
    }

    public async function confirm(
        string $question,
        bool $default = false,
    ): Awaitable<bool> {
        return await $this->choice(
            $question,
            vec['yes', 'no'],
            $default ? 'yes' : 'no',
        ) ===
            'yes';
    }
}
