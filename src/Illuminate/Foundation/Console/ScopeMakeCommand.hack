namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

/**
 * Laravel's make:scope. Scopes are generic over the model's field enum
 * and class, so the stub keeps them as type parameters.
 */
final class ScopeMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Scope';

    public function getName(): string {
        return 'make:scope';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the scope already exists',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/scope.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return \is_dir($this->laravel->path('Models'))
            ? $rootNamespace.'\\Models\\Scopes'
            : $rootNamespace.'\\Scopes';
    }
}
