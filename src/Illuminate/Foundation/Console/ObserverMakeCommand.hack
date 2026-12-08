namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:observer. An observer with --model is a
 * Hacklar\ModelObserverProvider whose registration maps the model events
 * to its static methods; one without is an empty class.
 * After prompting for the name, it asks for the model, as Laravel's
 * suggest() does.
 */
final class ObserverMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Observer';

    public function getName(): string {
        return 'make:observer';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the observer already exists',
            ),
            new InputOption(
                'model',
                'm',
                InputOption::VALUE_REQUIRED,
                'The model that the observer applies to',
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
        $modelClass = $this->parseModel($model);

        $parts = Str\split($modelClass, '\\');
        $base = $parts[C\count($parts) - 1];
        $replace = dict[
            'DummyFullModelClass' => $modelClass,
            '{{ namespacedModel }}' => $modelClass,
            '{{namespacedModel}}' => $modelClass,
            'DummyModelClass' => $base,
            '{{ model }}' => $base,
            '{{model}}' => $base,
            'DummyModelVariable' => \Illuminate\Support\Str::camel($base),
            '{{ modelVariable }}' => \Illuminate\Support\Str::camel($base),
            '{{modelVariable}}' => \Illuminate\Support\Str::camel($base),
        ];

        return Str\replace_every($stub, $replace);
    }

    // Get the fully-qualified model class name.
    protected function parseModel(string $model): string {
        if (\preg_match('/[^\\w\\/\\\\]/', $model) === 1) {
            throw new \InvalidArgumentException(
                'Model name contains invalid characters.',
            );
        }

        return $this->qualifyModel($model);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('model') is nonnull
            ? $this->resolveStubPath('/stubs/observer.stub')
            : $this->resolveStubPath('/stubs/observer.plain.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Observers';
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
            'What model should be observed? (Optional)',
            $this->findAvailableModels(),
            '',
        );

        if ($model !== '') {
            $input->setOption('model', $model);
        }
    }
}
