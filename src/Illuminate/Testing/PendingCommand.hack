namespace Illuminate\Testing;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Console\QuestionAnswer;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Console\Kernel;
use type Illuminate\Testing\Console\{
    ExpectedChoice,
    FakeBufferedOutput,
    FakeOutputStyle,
};

/**
 * Laravel's PendingCommand: an Artisan call with output, question and
 * exit code expectations, run through the container's console kernel.
 * Hack differences:
 * - Laravel runs the command when the object is destroyed; here run()
 *   (or execute()) must be awaited, as destructors cannot await.
 * - Laravel keeps the expectations on the test case; here they are kept
 *   on the pending command, which takes the container rather than the
 *   test.
 * - Parameters are the command's argument tokens, as the kernel takes
 *   them. A command string with spaces is split into its tokens, as
 *   Laravel's Kernel::call() parses it, when no parameters are given.
 * - The Laravel Prompts expectations (expectsPromptsInfo and its
 *   siblings) are not ported. dd() returns an Awaitable to await. expectsTable() expects the plain
 *   table Command::table() writes; table styles are not ported.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class PendingCommand {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Support\Traits\Tappable;

    protected ?int $expectedExitCode = null;
    protected ?int $unexpectedExitCode = null;
    protected bool $hasExecuted = false;
    protected ?FakeOutputStyle $consoleOutput = null;
    protected vec<(string, QuestionAnswer)> $expectedQuestions = vec[];
    protected dict<string, ExpectedChoice> $expectedChoices = dict[];
    protected vec<string> $expectedOutput = vec[];
    protected vec<string> $expectedOutputSubstrings = vec[];
    protected keyset<string> $unexpectedOutput = keyset[];
    protected keyset<string> $unexpectedOutputSubstrings = keyset[];
    protected ?bool $expectsOutput = null;

    public function __construct(
        protected Container $app,
        protected string $command,
        protected vec<string> $parameters = vec[],
    ) {}

    // Specify a question that should be asked when the command runs.
    public function expectsQuestion(
        string $question,
        QuestionAnswer $answer,
    ): this {
        $this->expectedQuestions[] = tuple($question, $answer);
        return $this;
    }

    // Specify a confirmation question that should be asked.
    public function expectsConfirmation(
        string $question,
        string $answer = 'no',
    ): this {
        return
            $this->expectsQuestion($question, Str\lowercase($answer) === 'yes');
    }

    // Specify a question with choices that should be asked.
    public function expectsChoice(
        string $question,
        QuestionAnswer $answer,
        vec<string> $answers,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): this {
        $this->expectedChoices[$question] =
            shape('expected' => $answers, 'strict' => $strict);
        return $this->expectsQuestion($question, $answer);
    }

    // Specify a search question that should be asked.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function expectsSearch(
        string $question,
        QuestionAnswer $answer,
        string $search,
        vec<string> $answers,
    ): this {
        return $this->expectsQuestion($question, $search)
            ->expectsChoice($question, $answer, $answers);
    }

    // Specify output that should be printed, or that some output should be.
    public function expectsOutput(?string $output = null): this {
        if ($output is null) {
            $this->expectsOutput = true;
            return $this;
        }
        $this->expectedOutput[] = $output;
        return $this;
    }

    // Specify output that should never be printed, or that no output
    // should be.
    public function doesntExpectOutput(?string $output = null): this {
        if ($output is null) {
            $this->expectsOutput = false;
            return $this;
        }
        $this->unexpectedOutput[] = $output;
        return $this;
    }

    public function expectsOutputToContain(string $string): this {
        $this->expectedOutputSubstrings[] = $string;
        return $this;
    }

    public function doesntExpectOutputToContain(string $string): this {
        $this->unexpectedOutputSubstrings[] = $string;
        return $this;
    }

    // Specify a table that should be printed.
    public function expectsTable(
        vec<string> $headers,
        vec<vec<string>> $rows,
    ): this {
        foreach (
            \HackCompat\Console\Components::tableLines($headers, $rows) as $line
        )
            $this->expectsOutput($line);
        return $this;
    }

    public function assertExitCode(int $exitCode): this {
        $this->expectedExitCode = $exitCode;
        return $this;
    }

    public function assertNotExitCode(int $exitCode): this {
        $this->unexpectedExitCode = $exitCode;
        return $this;
    }

    public function assertSuccessful(): this {
        return $this->assertExitCode(0);
    }

    public function assertOk(): this {
        return $this->assertSuccessful();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertFailed(): this {
        return $this->assertNotExitCode(0);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function execute(): Awaitable<int> {
        return $this->run();
    }

    // Run the command, check the expectations, and return the exit code.
    public async function run(): Awaitable<int> {
        $this->hasExecuted = true;
        $output = $this->mockConsoleOutput();
        $this->consoleOutput = $output;
        $this->flushExpectations();
        list($command, $parameters) = $this->parseCommand();
        try {
            $exitCode = await $this->app
                ->get<Kernel>()
                ->call($command, $parameters, $output);
        } catch (\Illuminate\Console\PromptValidationException $_) {
            $exitCode = 1; // Command::FAILURE
        }
        $expected = $this->expectedExitCode;
        $unexpected = $this->unexpectedExitCode;
        if ($expected is nonnull) {
            Assert::assertEquals(
                $expected,
                $exitCode,
                'Expected status code '.
                (string)$expected.
                ' but received '.
                (string)$exitCode.
                '.',
            );
        } else if ($unexpected is nonnull) {
            Assert::assertNotEquals(
                $unexpected,
                $exitCode,
                'Unexpected status code '.(string)$unexpected.' was received.',
            );
        }
        $this->verifyExpectations($output);
        return $exitCode;
    }

    // Run the command without checking expectations, dump its exit code
    // and output, and end the script. Awaited, as run() is.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dd(): Awaitable<noreturn> {
        $this->hasExecuted = true;
        $output = $this->mockConsoleOutput();
        $this->consoleOutput = $output;
        list($command, $parameters) = $this->parseCommand();
        $exitCode = await $this->app
            ->get<Kernel>()
            ->call($command, $parameters, $output);
        \var_dump(dict['exitCode' => $exitCode, 'output' => $this->output()]);
        exit(1);
    }

    // Whether run() has been called.
    private function hasExecuted(): bool {
        return $this->hasExecuted;
    }

    // The command's output, once it has run.
    public function output(): string {
        return $this->consoleOutput?->getBufferedOutput()?->fetch() ?? '';
    }

    private function parseCommand(): (string, vec<string>) {
        $command = Str\trim($this->command);
        if (
            !C\is_empty($this->parameters) || !Regex\matches($command, re'/\s/')
        )
            return tuple($command, $this->parameters);
        $tokens = Vec\map(
            Regex\every_match(
                $command,
                re'/"((?:[^"\\\\]|\\\\.)*)"|\'([^\']*)\'|(\S+)/',
            ),
            // Unmatched trailing groups are absent at runtime.
            $match ==> {
                $groups = Shapes::toDict($match);
                $bare = idx($groups, 3, '');
                if ($bare !== '') return $bare;
                $single = idx($groups, 2, '');
                return $single !== ''
                    ? $single
                    : Str\replace(idx($groups, 1, ''), '\\"', '"');
            },
        );
        return tuple($tokens[0], Vec\drop($tokens, 1));
    }

    protected function verifyExpectations(FakeOutputStyle $output): void {
        $failure = $output->failure();
        if ($failure is nonnull) Assert::fail($failure);
        foreach ($output->choices() as $question => $answers) {
            $message = 'Question "'.$question.'" has different options.';
            $actual = $answers['actual'] ?? null;
            if ($answers['strict'])
                Assert::assertEquals($answers['expected'], $actual, $message);
            else
                Assert::assertEqualsCanonicalizing(
                    $answers['expected'],
                    $actual,
                    $message,
                );
        }
        $failure = $output->getBufferedOutput()->failure();
        if ($failure is nonnull) Assert::fail($failure);
    }

    protected function mockConsoleOutput(): FakeOutputStyle {
        return new FakeOutputStyle(
            new FakeBufferedOutput(
                $this->expectedOutput,
                $this->expectedOutputSubstrings,
                vec($this->unexpectedOutput),
                vec($this->unexpectedOutputSubstrings),
                $this->expectsOutput,
            ),
            $this->expectedQuestions,
            $this->expectedChoices,
        );
    }

    protected function flushExpectations(): void {
        $this->expectedOutput = vec[];
        $this->expectedOutputSubstrings = vec[];
        $this->unexpectedOutput = keyset[];
        $this->unexpectedOutputSubstrings = keyset[];
        $this->expectedQuestions = vec[];
        $this->expectedChoices = dict[];
        $this->expectsOutput = null;
    }
}
