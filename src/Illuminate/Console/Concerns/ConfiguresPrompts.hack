namespace Illuminate\Console\Concerns;

use type Illuminate\Console\PromptValidationException;
use type Illuminate\Validation\{RuleSet, Validator};

// Laravel's $required for a prompt: whether an answer is required, or the
// message to show when it is missing.
case type PromptRequired = bool | string;

/**
 * Laravel's prompt configuration for commands. Hack differences:
 * - Laravel Prompts is not a dependency: the command's OutputStyle asks
 *   the questions (ask(), secret(), select(), multiSelect(), confirm())
 *   and falls back to plain numbered prompts itself, so the select and
 *   multi-select fallbacks are not ported. configurePrompts() points the
 *   prompts (the components factory) at the input's output, which already
 *   knows whether it is interactive, and restorePrompts() points them back
 *   at the command's output after a nested command.
 * - promptUntilValid() takes the prompt as an async closure and a
 *   validation closure; validatePrompt() takes the rules, messages and
 *   attribute names as arguments where Laravel also accepts a stdClass
 *   holding them.
 * - The validator is built directly, as there is no validation factory
 *   binding; it uses Laravel's English messages.
 * - A failed answer throws PromptValidationException when the output is
 *   not interactive or the application is running unit tests; otherwise
 *   the prompt is asked again, as in Laravel.
 */
trait ConfiguresPrompts {
    abstract public function getOutput(): \Illuminate\Console\OutputStyle;

    abstract public function outputComponents(
    ): \Illuminate\Console\View\Components\Factory;

    abstract public function setOutput(
        \Illuminate\Console\OutputStyle $output,
    ): void;

    // Configure the prompts' output.
    protected function configurePrompts(
        \Illuminate\Console\CommandInput $input,
    ): void {
        $this->setOutput($input->io);
    }

    // Restore the prompts output.
    protected function restorePrompts(): void {
        $this->setOutput($this->getOutput());
    }

    // Prompt the user until the given validation callback passes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected async function promptUntilValid<TResult>(
        (function(): Awaitable<TResult>) $prompt,
        PromptRequired $required,
        ?(function(TResult): ?string) $validate,
    ): Awaitable<TResult> {
        while (true) {
            $result = await $prompt();

            if ($required !== false && self::isEmptyAnswer($result)) {
                await $this->outputComponents()
                    ->error($required is string ? $required : 'Required.');

                if ($this->failsPromptsImmediately()) {
                    throw new PromptValidationException();
                }
                continue;
            }

            $error = $validate is null ? null : $validate($result);

            if ($error is nonnull && $error !== '') {
                await $this->outputComponents()->error($error);

                if ($this->failsPromptsImmediately()) {
                    throw new PromptValidationException();
                }
                continue;
            }

            return $result;
        }
    }

    // Validate the given prompt value using the validator. A single rule
    // set validates the "answer" field; a dict names the field.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function validatePrompt(
        mixed $value,
        ?RuleSet $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
        string $field = 'answer',
    ): ?string {
        if ($rules is null || $rules === vec[]) {
            return null;
        }

        $error = $this->getPromptValidatorInstance(
            $field,
            $value,
            $rules,
            $messages,
            $attributes,
        )
            ->errors()
            ->first();
        return $error === '' ? null : $error;
    }

    // Get the validator instance that should be used to validate prompts.
    protected function getPromptValidatorInstance(
        string $field,
        mixed $value,
        RuleSet $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): Validator {
        return new Validator(
            null,
            dict[$field => $value],
            dict[$field => $rules],
            $messages === dict[] ? $this->validationMessages() : $messages,
            $attributes === dict[]
                ? $this->validationAttributes()
                : $attributes,
        );
    }

    // Get the validation messages that should be used during prompt
    // validation.
    protected function validationMessages(): dict<string, string> {
        return dict[];
    }

    // Get the validation attributes that should be used during prompt
    // validation.
    protected function validationAttributes(): dict<string, string> {
        return dict[];
    }

    // Hack-only: Laravel's empty-answer check for a required prompt.
    private static function isEmptyAnswer(mixed $result): bool {
        return $result === '' || $result === vec[] || $result === false;
    }

    // Hack-only: whether a failed answer throws rather than asking again,
    // where Laravel checks runningUnitTests().
    private function failsPromptsImmediately(): bool {
        if (!$this->getOutput()->interactive) return true;
        $container = \Illuminate\Container\Container::getInstance();
        return $container->bound<\Illuminate\Foundation\Application>() &&
            $container->get<\Illuminate\Foundation\Application>()
                ->runningUnitTests();
    }
}
