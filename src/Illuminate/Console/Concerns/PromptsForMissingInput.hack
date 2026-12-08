namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\{CommandInput, PromptValidationException};
use type Illuminate\Contracts\Console\PromptsForMissingInput as PromptsForMissingInputContract
;
use type Hacklar\CommandUsageError;

/**
 * How a missing argument is asked for: Laravel's string label, its
 * [label, placeholder] pair, or its closure that supplies the value
 * ('using' here).
 */
type MissingArgumentPrompt = shape(
    ?'label' => string,
    ?'placeholder' => string,
    ?'using' => (function(): Awaitable<string>),
);

/**
 * Laravel's prompting for required arguments the command was run without.
 * Hack differences:
 * - Questions go through the command's OutputStyle (its ask(), which the
 *   testing FakeOutputStyle answers) in place of Laravel Prompts' text().
 *   The placeholder is kept for the caller but not shown, as ask() has no
 *   placeholder.
 * - The arguments are set on the CommandInput by position.
 * - Laravel's Symfony console skips interact() when the input is not
 *   interactive and then fails on the missing arguments; here
 *   promptForMissingArguments() raises that "Not enough arguments" error
 *   itself, as a command that prompts registers its arguments as optional.
 * - An empty answer fails with PromptValidationException after the error
 *   is written, as Laravel's prompt does in unit tests; a terminal asks
 *   again.
 * - didReceiveOptions() takes the CommandInput, which holds only the
 *   options given, and compares each with its declared default.
 * - Command uses the trait, as in Laravel; interact() is its own hook
 *   here (Laravel's calls Symfony's parent interact(), a no-op).
 */
trait PromptsForMissingInput {
    abstract public function getDefinition(): (
        string,
        vec<\HackCompat\Console\InputArgument>,
        vec<\HackCompat\Console\InputOption>,
    );

    abstract public function getOutput(): \Illuminate\Console\OutputStyle;

    abstract public function outputComponents(
    ): \Illuminate\Console\View\Components\Factory;

    // Interact with the user before validating the input: Symfony's
    // interact() hook, which Command runs after setting the input and
    // before the handler.
    protected async function interact(CommandInput $input): Awaitable<void> {
        if ($this is PromptsForMissingInputContract) {
            await $this->promptForMissingArguments($input);
        }
    }

    // Prompt the user for any missing arguments.
    protected async function promptForMissingArguments(
        CommandInput $input,
    ): Awaitable<void> {
        $missing = vec[];
        foreach ($this->getDefinition()[1] as $position => $argument) {
            if ($argument->getName() === 'command' || !$argument->isRequired())
                continue;
            $given = $input->arguments[$position] ?? null;
            if ($given is null || Str\trim($given) === '')
                $missing[] = tuple($position, $argument);
        }
        if (C\is_empty($missing)) return;

        if (!$this->getOutput()->interactive)
            throw new CommandUsageError(
                'Not enough arguments (missing: "'.
                Str\join(Vec\map($missing, $one ==> $one[1]->getName()), ', ').
                '").',
            );

        $prompts = $this->promptForMissingArgumentsUsing();
        foreach ($missing as list($position, $argument)) {
            $name = $argument->getName();
            $prompt = $prompts[$name] ?? shape();
            $using = Shapes::idx($prompt, 'using');
            if ($using is nonnull) {
                self::setArgument($input, $position, await $using());
                continue;
            }

            $description = $argument->getDescription();
            $label = Shapes::idx($prompt, 'label') ??
                'What is '.
                    \lcfirst($description !== '' ? $description : 'the '.$name).
                    '?';

            $answer = await $this->getOutput()->ask(
                $label,
                null,
                $value ==> Str\trim($value) === ''
                    ? 'The '.$name.' is required.'
                    : null,
            );
            if (Str\trim($answer) === '') {
                await $this->outputComponents()
                    ->error('The '.$name.' is required.');
                throw new PromptValidationException();
            }

            self::setArgument($input, $position, $answer);
        }

        await $this->afterPromptingForMissingArguments($input);
    }

    // Laravel's $input->setArgument(): positional arguments here.
    private static function setArgument(
        CommandInput $input,
        int $position,
        string $value,
    ): void {
        $arguments = $input->arguments;
        while (C\count($arguments) < $position)
            $arguments[] = '';
        if (C\count($arguments) === $position) {
            $arguments[] = $value;
        } else {
            $arguments[$position] = $value;
        }
        $input->arguments = $arguments;
    }

    // Prompt for missing input arguments using the returned questions.
    protected function promptForMissingArgumentsUsing(
    ): dict<string, MissingArgumentPrompt> {
        return dict[];
    }

    // Perform actions after the user was prompted for missing arguments.
    protected async function afterPromptingForMissingArguments(
        CommandInput $_input,
    ): Awaitable<void> {}

    // Whether the input contains any options that differ from the default
    // values.
    protected function didReceiveOptions(CommandInput $input): bool {
        return C\any(
            $this->getDefinition()[2],
            $option ==> {
                $given = $input->option($option->getName());
                if ($given is null) return false;
                $default = $option->getDefault();
                return !$option->acceptValue() || $given !== $default;
            },
        );
    }
}
