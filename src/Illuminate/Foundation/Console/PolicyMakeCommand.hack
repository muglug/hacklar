namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:policy. A policy with --model implements
 * HackCompat\Auth\Policy for the model and maps its ability names to its
 * methods. The gate identifies users by an identity string, so the
 * methods take a string user and there is no --guard; viewAny and create,
 * which receive no model, are left to the gate's defined abilities.
 * After prompting for the name, it asks for the model, as Laravel's
 * suggest() does.
 */
final class PolicyMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Policy';

    public function getName(): string {
        return 'make:policy';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the policy already exists',
            ),
            new InputOption(
                'model',
                'm',
                InputOption::VALUE_REQUIRED,
                'The model that the policy applies to',
            ),
        ];
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        $stub = parent::buildClass($name);
        $model = $this->option('model');

        return $model is nonnull ? $this->replaceModel($stub, $model) : $stub;
    }

    // Replace the model for the given stub.
    protected function replaceModel(string $stub, string $model): string {
        $model = Str\replace($model, '/', '\\');

        $namespacedModel = Str\starts_with($model, '\\')
            ? Str\trim($model, '\\')
            : $this->qualifyModel($model);

        $parts = Str\split(Str\trim($model, '\\'), '\\');
        $model = $parts[C\count($parts) - 1];
        $variable = \Illuminate\Support\Str::camel($model);

        return Str\replace_every($stub, dict[
            'NamespacedDummyModel' => $namespacedModel,
            '{{ namespacedModel }}' => $namespacedModel,
            '{{namespacedModel}}' => $namespacedModel,
            'DummyModel' => $model,
            '{{ model }}' => $model,
            '{{model}}' => $model,
            'dummyModel' => $variable,
            '{{ modelVariable }}' => $variable,
            '{{modelVariable}}' => $variable,
        ]);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('model') is nonnull
            ? $this->resolveStubPath('/stubs/policy.stub')
            : $this->resolveStubPath('/stubs/policy.plain.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Policies';
    }

    // Perform actions after the user was prompted for missing arguments.
    <<__Override>>
    protected async function afterPromptingForMissingArguments(
        \Illuminate\Console\CommandInput $input,
    ): Awaitable<void> {
        if (
            $this->isReservedName($this->getNameInput()) ||
            $this->didReceiveOptions($input)
        ) {
            return;
        }

        $model = await $this->outputComponents()->askWithCompletion(
            'What model should this policy apply to? (Optional)',
            $this->findAvailableModels(),
            '',
        );

        if ($model !== '') {
            $input->setOption('model', $model);
        }
    }
}
